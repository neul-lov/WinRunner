"""mono-assembly-load.py <mscorlib.dll of Wine Mono 11.3.0>: a failing AppDomain.AssemblyLoad handler no longer ends the program.

Windows ignores errors of these handlers; Mono stops with "assembly.c:1900 is_ok (hook_error)". WPF relies on that: while one
thread starts it, another may load an assembly, and its handler then runs too early (XamlSchemaContext.InitializeAssemblyLoadHook).
WPF programs such as dnSpy ended at the start, about 1 in 15 times. DoAssemblyLoad also read the event twice, so a handler
removed in between had the same effect. The new body reads it once and ignores errors, the same as this C#:
    var h = AssemblyLoad; try { if (h != null) h (this, new AssemblyLoadEventArgs (assembly)); } catch (Exception) { }
The class library is MIT licensed. The new body goes into unused space at the end of .text, so nothing else moves."""
import hashlib,os,struct,sys
SUM='b715602dfd62e0eec01c8f2167fb6afee859ea7e6513eed2c7b8aeafc6da33d9'
RAW,VA,SIZE,ROW=0x200,0x2000,0x475854,0x21ac96+6068*18
p=sys.argv[1]; d=bytearray(open(p,'rb').read()); h=bytes.fromhex
field,ctor,invoke,exc=h('7bb1160004'),h('7391050006'),h('6f94050006'),h('0b020002')
call=b'\x02\x03'+ctor+invoke                    # this, new args(assembly), Invoke
body=b'\x02'+field+b'\x25\x2d\x03\x26\xde'      # load, dup, brtrue call, pop, leave
end=len(body)+1+len(call)+2+3                   # offset of the final ret
code=body+bytes([end-len(body)-1])+call+b'\xde\x03'+b'\x26\xde\x00'+b'\x2a'
assert code[end]==0x2a and len(code)==end+1
tryend=end-3; at=SIZE+(-SIZE%4)
new=struct.pack('<HHII',0x300B,8,len(code),0)+code; new+=bytes(-len(new)%4)
new+=bytes([1,16,0,0])+struct.pack('<HHBHB',0,0,tryend,tryend,3)+exc
if d[ROW:ROW+4]==struct.pack('<I',VA+at): sys.exit(print('already done'))
if hashlib.sha256(d).hexdigest()!=SUM: sys.exit('not the mscorlib.dll of Wine Mono 11.3.0')
assert d[ROW:ROW+4]==struct.pack('<I',0x5b20a) and not any(d[RAW+at:RAW+at+len(new)])
d[RAW+at:RAW+at+len(new)]=new; d[ROW:ROW+4]=struct.pack('<I',VA+at)
s=d.index(b'.text\0\0\0'); assert d[s+8:s+12]==struct.pack('<I',SIZE); d[s+8:s+12]=struct.pack('<I',at+len(new))
open(p+'.new','wb').write(d); os.replace(p+'.new',p); print('patched')
