// Run offline after building and testing all three archives. Only the public key belongs in Git.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const [command,keyPath,folder]=process.argv.slice(2);
const pubFile=path.join(__dirname,'public.key');
const version=fs.readFileSync(path.join(__dirname,'version.txt'),'utf8').trim();
const publicBytes=key=>crypto.createPublicKey(key).export({format:'jwk'}).x;
if(!keyPath||path.resolve(keyPath).startsWith(path.resolve(__dirname,'..')+path.sep))
  throw Error('Provide a private key path outside the repository');
if(command==='init'){
  if(fs.existsSync(pubFile))throw Error('A public key already exists');
  const {privateKey}=crypto.generateKeyPairSync('ed25519');
  fs.writeFileSync(keyPath,privateKey.export({format:'pem',type:'pkcs8'}),{mode:0o600,flag:'wx'});
  fs.writeFileSync(pubFile,publicBytes(privateKey)+'\n',{flag:'wx'});
}else if(command==='sign'&&folder){
  const key=crypto.createPrivateKey(fs.readFileSync(keyPath));
  if(publicBytes(key)!==fs.readFileSync(pubFile,'utf8').trim())throw Error('Wrong signing key');
  const assets={};
  for(const platform of ['macos-arm64','linux-x64','windows-x64']){
    const name='BlankSound-'+version+'-'+platform+(platform==='linux-x64'?'.tar.gz':'.zip');
    const blob=fs.readFileSync(path.join(folder,name));
    assets[platform]={sha256:crypto.createHash('sha256').update(blob).digest('hex'),size:blob.length};
  }
  const bytes=Buffer.from(JSON.stringify({app:'tbhworld/BlankSound',version,assets}));
  const signature=crypto.sign(null,bytes,key).toString('base64');
  fs.writeFileSync(path.join(folder,'BlankSound-updates.json'),JSON.stringify({payload:bytes.toString('base64'),signature})+'\n');
}else throw Error('Usage: node sign.cjs sign /private/key.pem /release/directory');
