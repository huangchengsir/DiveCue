import {openLibrary} from './library.mjs';
import {createHash} from 'node:crypto';
import {readFileSync,mkdirSync} from 'node:fs';
import {join} from 'node:path';

try{
  const root=join(process.env.LOCALAPPDATA,'SkydiveRelay');
  const body=readFileSync(0,'utf8');
  if(Buffer.byteLength(body)>131072)throw Error();
  mkdirSync(root,{recursive:true});
  const db=openLibrary(join(root,'tasks.sqlite'),{offline:true,revision(name){
    try{return createHash('sha256').update(readFileSync(join(root,'tools','tool-'+name+'.bin'))).digest('hex')}
    catch{return null}
  }});
  try{
    const {code,data}=db.handle(JSON.parse(body));
    if(code>=400){console.error('RELAY_ERROR http_'+code+' '+data.error);process.exitCode=1;}
    else console.log(JSON.stringify(data));
  }finally{db.close()}
}catch{console.error('RELAY_ERROR http_503 library_unavailable');process.exitCode=1}
