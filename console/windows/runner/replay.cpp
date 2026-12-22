// Silent local replay. Media Foundation runs off the Flutter platform thread.
#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <shlobj.h>
#include <wrl/client.h>
#include <algorithm>
#include <condition_variable>
#include <mutex>
#include <thread>

namespace {
using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;
constexpr DWORD video = static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM);
constexpr LONGLONG ms = 10000;
struct Frame {
  std::vector<uint8_t> rgba;
  size_t w, h;
};
class Replay final : public flutter::Plugin {
  flutter::MethodChannel<Value> channel_;
  std::shared_ptr<Frame> pending_;
  int32_t session_ = 0;
  std::thread thread_;
  std::mutex mutex_;
  std::condition_variable wake_;
  bool stop_ = false;
  HRESULT status_ = S_OK;
  LONGLONG duration_ = 0, position_ = -1, requested_ = -1;
  double ratio_ = 1;

  void Close() {
    {
      std::lock_guard<std::mutex> guard(mutex_);
      stop_ = true;
      wake_.notify_one();
    }
    if (thread_.joinable()) thread_.join();
    pending_.reset();
  }

  bool Open(const std::string& file) {
    if (file.size() != 36 || file.substr(32) != ".mp4" ||
        file.find_first_not_of("0123456789abcdef") != 32) return false;
    PWSTR dir = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &dir))) return false;
    auto path = std::wstring(dir) + L"\\SkydiveRelay\\history\\" +
                std::wstring(file.begin(), file.end());
    CoTaskMemFree(dir);
    DWORD attr = GetFileAttributesW(path.c_str());
    if (attr == INVALID_FILE_ATTRIBUTES || (attr & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) return false;
    Close();
    ++session_;
    stop_ = false;status_ = S_OK;
    duration_ = requested_ = 0;
    position_ = -1;
    thread_ = std::thread([this, path] {
      HRESULT status = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
      if (SUCCEEDED(status)) {
        status = MFStartup(MF_VERSION);
        if (SUCCEEDED(status)) {
          try { status = Decode(path); } catch(...) { status=E_FAIL; }
          MFShutdown();
        }
        CoUninitialize();
      }
      std::lock_guard<std::mutex> guard(mutex_);
      status_ = status;
    });
    return true;
  }

  static HRESULT Convert(IMFSample* sample, UINT32 w, UINT32 h, LONG stride, Frame& frame) {
    ComPtr<IMFMediaBuffer> buffer;
    HRESULT hr = sample->ConvertToContiguousBuffer(&buffer);
    if (FAILED(hr)) return hr;
    BYTE* src = nullptr;
    DWORD size = 0;
    hr = buffer->Lock(&src, nullptr, &size);
    if (FAILED(hr)) return hr;
    const auto pitch = std::abs(static_cast<int64_t>(stride));
    if (pitch < w*4 || pitch*h > size) {
      buffer->Unlock();
      return E_FAIL;
    }
    frame.w = w;
    frame.h = h;
    frame.rgba.resize(w*h*4);
    for (UINT32 y = 0; y < h; ++y) {
      auto p = src + (stride < 0 ? h-1-y : y)*pitch;
      auto q = frame.rgba.data() + y*w*4;
      for (UINT32 x = 0; x < w; ++x, p+=4, q+=4) {
        q[0]=p[2]; q[1]=p[1]; q[2]=p[0]; q[3]=255;
      }
    }
    return buffer->Unlock();
  }

  HRESULT Decode(const std::wstring& path) {
#define CHECK_MF(call) do { HRESULT hr = (call); if (FAILED(hr)) return hr; } while (0)
    ComPtr<IMFAttributes> config;
    ComPtr<IMFSourceReader> reader;
    ComPtr<IMFMediaType> output, actual;
    CHECK_MF(MFCreateAttributes(&config, 1));
    CHECK_MF(config->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, TRUE));
    CHECK_MF(MFCreateSourceReaderFromURL(path.c_str(), config.Get(), &reader));
    CHECK_MF(MFCreateMediaType(&output));
    CHECK_MF(output->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video));
    CHECK_MF(output->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32));
    CHECK_MF(reader->SetCurrentMediaType(video, nullptr, output.Get()));
    CHECK_MF(reader->GetCurrentMediaType(video, &actual));
    UINT32 w=0, h=0;
    CHECK_MF(MFGetAttributeSize(actual.Get(), MF_MT_FRAME_SIZE, &w, &h));
    if (!((w==1920 && h==1080) || (w==960 && h==660))) return E_INVALIDARG;
    LONG stride = static_cast<LONG>(MFGetAttributeUINT32(actual.Get(), MF_MT_DEFAULT_STRIDE, 0u-w*4));
    PROPVARIANT length{};
    CHECK_MF(reader->GetPresentationAttribute(static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION, &length));
    const LONGLONG total = length.vt == VT_UI8 ? static_cast<LONGLONG>(length.uhVal.QuadPart) : 0;
    PropVariantClear(&length);
    if (total<=0 || total>185000*ms) return E_FAIL;
    std::unique_lock<std::mutex> guard(mutex_);
    duration_=total;
    ratio_=static_cast<double>(w)/h;
    LONGLONG previous=-1;
    for (;;) {
      wake_.wait(guard,[this]{return stop_ || requested_>=0;});
      if (stop_) return S_OK;
      const auto target=std::min(total-1,requested_);
      requested_=-1;
      if (previous>=0 && target>=previous && target<previous+200*ms) continue;
      guard.unlock();
      if (target<previous || target>previous+1500*ms) {
        PROPVARIANT pos{};
        pos.vt=VT_I8;
        pos.hVal.QuadPart=target;
        CHECK_MF(reader->SetCurrentPosition(GUID_NULL,pos));
      }
      ComPtr<IMFSample> sample;
      LONGLONG pts=0;
      for (;;) {
        DWORD flags=0;
        sample.Reset();
        CHECK_MF(reader->ReadSample(video,0,nullptr,&flags,&pts,&sample));
        if (flags & (MF_SOURCE_READERF_ERROR | MF_SOURCE_READERF_ENDOFSTREAM)) return E_FAIL;
        // Windows may finalize the RGB stride on the first H.264 output sample.
        if (flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED) {
          ComPtr<IMFMediaType> changed;
          CHECK_MF(reader->GetCurrentMediaType(video, &changed));
          UINT32 next_w=0, next_h=0;
          GUID kind{};
          CHECK_MF(changed->GetGUID(MF_MT_SUBTYPE,&kind));
          CHECK_MF(MFGetAttributeSize(changed.Get(),MF_MT_FRAME_SIZE,&next_w,&next_h));
          // H.264 surfaces may be padded to a macroblock boundary, e.g. 1080 -> 1088.
          // Preserve the original presentation height and discard the padding.
          if (kind!=MFVideoFormat_RGB32 || next_w!=w ||
              (next_h!=h && next_h!=((h+15u)&~15u))) return E_INVALIDARG;
          stride=static_cast<LONG>(MFGetAttributeUINT32(changed.Get(),MF_MT_DEFAULT_STRIDE,static_cast<UINT32>(stride)));
        }
        if (sample && pts+200*ms>target) break;
        std::lock_guard<std::mutex> check(mutex_);
        if (stop_) return S_OK;
      }
      auto frame=std::make_shared<Frame>();
      CHECK_MF(Convert(sample.Get(),w,h,stride,*frame));
      guard.lock();
      pending_=std::move(frame);
      previous=position_=pts;
    }
#undef CHECK_MF
  }
 public:
  explicit Replay(flutter::PluginRegistrar* registrar)
      : channel_(registrar->messenger(),"divecue/replay",&flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler([this](const auto& call, auto result){
      const auto& op=call.method_name();
      const auto arg=call.arguments();
      if (op=="open") {
        auto file=arg?std::get_if<std::string>(arg):nullptr;
        if (!file || !Open(*file)) return result->Error("unavailable");
        return result->Success(Value(session_));
      }
      if (op=="close") {if (arg && std::get_if<int32_t>(arg) && std::get<int32_t>(*arg)==session_) Close();return result->Success();}
      std::lock_guard<std::mutex> guard(mutex_);
      if (!thread_.joinable() || FAILED(status_)) return result->Error("decoder-"+std::to_string(status_));
      if (op!="frame") return result->NotImplemented();
      const auto args=arg?std::get_if<flutter::EncodableList>(arg):nullptr;
      if (!args || args->size()!=2 || !std::get_if<int32_t>(&args->at(0)) ||
          std::get<int32_t>(args->at(0))!=session_) return result->Error("closed");
      auto time=std::get_if<int32_t>(&args->at(1));
      if (!time || *time<0 || *time>185000) return result->Error("position");
      requested_=*time*ms;
      wake_.notify_one();
      flutter::EncodableList data{
          Value(static_cast<int32_t>(position_<0?-1:position_/ms)),
          Value(static_cast<int32_t>(duration_/ms)), Value(ratio_)};
      if(pending_){
        data.emplace_back(static_cast<int32_t>(pending_->w));
        data.emplace_back(static_cast<int32_t>(pending_->h));
        data.emplace_back(std::move(pending_->rgba));
        pending_.reset();
      }
      result->Success(Value(std::move(data)));
    });
  }
  ~Replay() override { Close(); }
};
}  // namespace

void RegisterReplay(flutter::FlutterEngine* engine) {
  auto registrar=flutter::PluginRegistrarManager::GetInstance()->GetRegistrar<flutter::PluginRegistrar>(
      engine->GetRegistrarForPlugin("DiveCueReplay"));
  registrar->AddPlugin(std::make_unique<Replay>(registrar));
}
