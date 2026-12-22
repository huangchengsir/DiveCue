// Raw RGB32 from the host. This process never opens a capture device.
#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>
#include <cstdio>
#include <io.h>
#include <fcntl.h>
#include <vector>
using Microsoft::WRL::ComPtr;
static UINT32 W=960,H=660;
constexpr UINT32 FPS=5;
constexpr LONGLONG duration=10000000/FPS;
#define CHECK(expr) do { HRESULT hr_=(expr); if(FAILED(hr_)){fwprintf(stderr,L"MF line %d: %08lX\n",__LINE__,(unsigned long)hr_);return hr_;} } while(0)
HRESULT format(IMFMediaType *type,const GUID& subtype){
    CHECK(type->SetGUID(MF_MT_MAJOR_TYPE,MFMediaType_Video));
    CHECK(type->SetGUID(MF_MT_SUBTYPE,subtype));
    CHECK(type->SetUINT32(MF_MT_INTERLACE_MODE,MFVideoInterlace_Progressive));
    CHECK(MFSetAttributeSize(type,MF_MT_FRAME_SIZE,W,H));
    CHECK(MFSetAttributeRatio(type,MF_MT_FRAME_RATE,FPS,1));
    CHECK(MFSetAttributeRatio(type,MF_MT_PIXEL_ASPECT_RATIO,1,1));
    return S_OK;
}
HRESULT encode(const wchar_t *file){
    ComPtr<IMFSinkWriter> writer;
    ComPtr<IMFMediaType> out,in;
    DWORD index=0;
    CHECK(MFCreateSinkWriterFromURL(file,nullptr,nullptr,&writer));
    CHECK(MFCreateMediaType(&out));
    CHECK(format(out.Get(),MFVideoFormat_H264));
    CHECK(out->SetUINT32(MF_MT_AVG_BITRATE,W==1920?4000000:900000));
    CHECK(writer->AddStream(out.Get(),&index));
    CHECK(MFCreateMediaType(&in));
    CHECK(format(in.Get(),MFVideoFormat_RGB32));
    CHECK(in->SetUINT32(MF_MT_DEFAULT_STRIDE,W*4));
    CHECK(writer->SetInputMediaType(index,in.Get(),nullptr));
    CHECK(writer->BeginWriting());
    const DWORD bytes=W*H*4;
    std::vector<BYTE> pixels(bytes);
    DWORD tick=0;
    int last=-1;
    while(fread(&tick,sizeof(tick),1,stdin)==1){
        if(tick>900 || (int)tick<=last || fread(pixels.data(),1,bytes,stdin)!=bytes)return E_INVALIDARG;
        last=(int)tick;
        ComPtr<IMFMediaBuffer> buffer;
        ComPtr<IMFSample> sample;
        CHECK(MFCreateMemoryBuffer(bytes,&buffer));
        BYTE *dest=nullptr;
        CHECK(buffer->Lock(&dest,nullptr,nullptr));
        memcpy(dest,pixels.data(),bytes);
        CHECK(buffer->Unlock());
        CHECK(buffer->SetCurrentLength(bytes));
        CHECK(MFCreateSample(&sample));
        CHECK(sample->AddBuffer(buffer.Get()));
        CHECK(sample->SetSampleTime(duration*tick));
        CHECK(sample->SetSampleDuration(duration));
        CHECK(writer->WriteSample(index,sample.Get()));
    }
    if(last<0)return E_FAIL;
    return writer->Finalize();
}
int wmain(int argc,wchar_t **argv){
    if(argc==3 && wcscmp(argv[2],L"--desktop")==0){W=1920;H=1080;}
    else if(argc!=2)return 1;
    if(_setmode(_fileno(stdin),_O_BINARY)==-1)return 1;
    if(FAILED(CoInitializeEx(nullptr,COINIT_MULTITHREADED)))return 2;
    if(FAILED(MFStartup(MF_VERSION)))return 3;
    HRESULT status=encode(argv[1]);
    MFShutdown();
    CoUninitialize();
    return FAILED(status)?4:0;
}
