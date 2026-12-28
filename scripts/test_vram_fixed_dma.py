"""Linked exact scalar-oracle comparisons for synchronous fixed-port VRAM MDMA."""
from itertools import product
import sys
from linked_cpu_regression import CPU, load_elf
SEM=0x0404001c
class Bus(CPU):
 def __init__(self,m,s,source,length,busy):
  super().__init__(m);self.vram=s['vram']&0x1fffffff;self.source=source;self.end=source+length;self.reads=[];self.polls=0;self.busy=busy;self.held=False;self.allow_rcp_writes=True
 def read(self,a,size=4):
  k=a&0x1fffffff
  if k==SEM:
   assert size==4;self.polls+=1
   if self.busy:self.busy-=1;return 1
   assert not self.held;self.held=True;return 0
  if self.source<=k<self.end:
   assert size==1;self.reads.append(k);return (k*47+(k>>8)+19)&255
  return super().read(a,size)
 def write(self,a,v,size=4):
  k=a&0x1fffffff
  if k==SEM:
   assert self.held and not self.busy and not v and size==4;self.held=False;return
  if self.vram<=k<self.vram+65536:assert self.polls and not self.held and not self.busy
  super().write(a,v,size)
def test(elf):
 mem,s=load_elf(elf);dirty=s['vram_table']&0x1fffffff
 def run(mode,ch,port,pos,source,n,inc,busy):
  c=Bus(mem.copy(),s,source,n,busy);c.pattern();c.regs[5]=1<<ch;c.regs[21]=0x3000
  c.write(s['vmadd'],pos,2);c.write(s['vram_trans'],0);c.write(s['vram_incl'],inc if port==0x18 else 0,1);c.write(s['vram_inch'],inc if port==0x19 else 0,1)
  c.write(s['dmapx']+ch,mode,1);c.write(s['bbadx']+ch,port,1);c.write(s['a1tbx']+4*ch,source);c.write(s['dastbx']+4*ch,0x5a0000+n);c.memory_writes.clear()
  c.execute(s['write_mdmaen'],max_steps=n*150+1000)
  assert c.reads==list(range(source,source+n));assert c.polls==busy+(1 if mode==0 else n),(mode,c.polls,n,busy)
  assert not c.held and not c.busy and c.read(s['io_disable'],1)==0
  assert c.regs[21]&0xffffffff==(0x3000-n*8)&0xffffffff
  assert c.read(s['a1tbx']+4*ch)==(source&~65535)|((source+n)&65535)
  assert c.read(s['dastbx']+4*ch)==0x5a0000 and c.read(s['vmadd'],2)==(pos+n*inc)&0x7fff
  actual={}
  for a,size,v in c.memory_writes:
   if c.vram<=a<c.vram+65536 or dirty<=a<dirty+1024:
    for j,b in enumerate(v.to_bytes(size,'big')):actual[a+j]=b
  expected={}
  for i in range(n):
   addr=(((pos+i*inc)&0x7fff)<<1)+(port==0x18);k=source+i;expected[c.vram+addr]=(k*47+(k>>8)+19)&255;expected[dirty+(addr>>6)]=31
  assert actual==expected
  return actual,[c.regs[i] for i in (2,4,5,*range(16,26),28,30)],c.steps
 cases=0;deltas=[]
 for ch,port,inc,pos,(source,n) in product((0,3,7),(0x18,0x19),(0,1,32,128),(0,31,0x7fff),((0x000a1b,65),(0x011ff0,16),(0x801ff0,16),(0x3f0010,32),(0x7e1ffe,33),(0x7fffe0,32))):
  args=ch,port,pos,source,n,inc,cases%4;a,b=run(0,*args),run(2,*args);assert a[:2]==b[:2],(args,a[1],b[1]);deltas.append((b[2]-a[2])/n);cases+=1
 # Fall back for all unsupported memory/port/address step/remap conditions.
 for source,n,mode,port,remap in ((0x002000,32,0,0x18,0),(0x001ff0,32,0,0x18,0),(0x401000,32,0,0x18,0),(0x7efff0,32,0,0x18,0),(0x7e0100,15,0,0x18,0),(0x7e0100,0,0,0x18,0),(0x7e0100,32,8,0x18,0),(0x7e0100,32,16,0x18,0),(0x7e0100,32,0,0x1a,0),(0x7e0100,32,0,0x18,1),(0x7e0100,32,1,0x19,0)):
  c=Bus(mem.copy(),s,source,n,0);c.pattern();c.regs[5]=1;c.regs[21]=0x3000;c.write(s['dmapx'],mode,1);c.write(s['bbadx'],port,1);c.write(s['a1tbx'],source);c.write(s['dastbx'],n);c.write(s['vram_trans'],remap);c.execute(s['write_mdmaen'],stop=s['cpu_io'],max_steps=160);assert not c.polls and not c.reads
 print('FIXED_VRAM_DMA_LINKED PASS',cases,'exact mode0 vs mode2 cases, mean instructions saved per byte',round(sum(deltas)/len(deltas),3),'min',round(min(deltas),3),'max',round(max(deltas),3))
if __name__=='__main__':test(sys.argv[1])
