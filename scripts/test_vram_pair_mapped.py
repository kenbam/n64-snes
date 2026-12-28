"""Exact linked mapped-source paired MDMA with actual linked ROM refill/eviction."""
from itertools import product
import sys
from linked_cpu_regression import CPU, load_elf
SEM=0x0404001c
class Bus(CPU):
 def __init__(self,m,s,src,n,busy,kind,refill):
  super().__init__(m);self.s=s;self.src=src;self.end=src+n;self.reads=[];self.busy=busy;self.polls=0;self.held=False;self.allow_rcp_writes=True;self.vram=s['vram']&0x1fffffff;self.refill=refill;self.refills=0
  self.cp.update({0:3,10:src&~8191,14:0x80123450,12:0x401});self.kind=kind
  self.write(s['memory_map']+(src>>13)*4,kind)
  if refill=='evict':
   self.write(s['rom_pointer'],3,1);self.write(s['rom_entries']+12,0x10222000);self.write(s['rom_addrs']+12,0x402000>>11)
   self.tlb[5]=(0x402000,0x1b,0x5b,0);self.write(s['memory_map']+(0x402000>>11),0x1b)
 def read(self,a,size=4):
  k=a&0x1fffffff
  if k==SEM:
   assert size==4;self.polls+=1
   if self.busy:self.busy-=1;return 1
   assert not self.held;self.held=True;return 0
  if self.src<=k<self.end:
   assert size==1
   if self.refill and not self.refills:
    self.refills+=1;self.cp[8]=a;self.cp[12]|=2
    # Execute the actual linked exception body (including PI transfer setup,
    # map/entry update, optional TLB probe/eviction, TLBWI, ERET). The outer
    # LBU then resumes and returns the same byte from deterministic ROM/WRAM.
    assert self.execute(self.s['tlbl_exception'],max_steps=1000)=='eret'
    assert not self.cp[12]&2
   self.reads.append(k);return (k*47+(k>>8)+19)&255
  return super().read(a,size)
 def write(self,a,v,size=4):
  k=a&0x1fffffff
  if k==SEM:
   assert self.held and not self.busy and not v and size==4;self.held=False;return
  if self.vram<=k<self.vram+65536:assert self.polls and not self.held and not self.busy
  super().write(a,v,size)
def test(elf):
 mem,s=load_elf(elf);dirty=s['vram_table']&0x1fffffff
 def run(mode,ch,pos,src,n,kind,refill,busy):
  c=Bus(mem.copy(),s,src,n,busy,kind,refill);c.pattern();c.regs[5]=1<<ch;c.regs[21]=0x3000
  c.write(s['vmadd'],pos,2);c.write(s['vram_trans'],0);c.write(s['vram_incl'],0,1);c.write(s['vram_inch'],1,1)
  c.write(s['dmapx']+ch,mode,1);c.write(s['bbadx']+ch,0x18,1);c.write(s['a1tbx']+4*ch,src);c.write(s['dastbx']+4*ch,0x5a0000+n);c.memory_writes.clear()
  c.execute(s['write_mdmaen'],max_steps=n*130+2000)
  assert c.reads==list(range(src,src+n));assert c.polls==busy+(1 if mode==1 else n),(mode,c.polls,n,busy)
  assert not c.held and not c.busy and c.read(s['io_disable'],1)==0
  assert c.regs[21]&0xffffffff==(0x3000-n*8)&0xffffffff
  assert c.read(s['a1tbx']+4*ch)==(src&~65535)|((src+n)&65535)
  assert c.read(s['dastbx']+4*ch)==0x5a0000 and c.read(s['vmadd'],2)==(pos+n//2)&0x7fff
  assert c.refills==int(bool(refill))
  actual={};other=[]
  for a,size,v in c.memory_writes:
   if c.vram<=a<c.vram+65536 or dirty<=a<dirty+1024:
    for j,b in enumerate(v.to_bytes(size,'big')):actual[a+j]=b
   elif a>=0x04000000 or (s['memory_map']&0x1fffffff)<=a<(s['memory_map']&0x1fffffff)+8192 or a in ((s['rom_pointer']&0x1fffffff),((s['rom_entries']&0x1fffffff)+12),((s['rom_addrs']&0x1fffffff)+12)):
    other.append((a,size,v))
  expected={}
  for i in range(n):
   off=(pos*2+(i^1))&65535;k=src+i;expected[c.vram+off]=(k*47+(k>>8)+19)&255;expected[dirty+(off>>6)]=31
  assert actual==expected
  if kind>=0x10000000 and refill:
   assert c.read(0xa4600004)==kind and c.read(0xa460000c)==0x1fff
   assert c.read(s['memory_map']+(src>>13)*4)!=kind
   if refill=='evict':assert c.tlb[5][0]==0x80000000 and c.read(s['memory_map']+(0x402000>>11))==0x10222000
  return actual,other,c.cp,c.tlb,[c.regs[i] for i in (2,4,5,*range(16,26),28,30)],c.steps
 cases=0;deltas=[]
 for ch,pos,(src,n),(kind,refill) in product((0,3,7),(0,31,0x7fff),((0x000a1b,66),(0x801fef,16),(0x400fff,18),(0xc01fe0,32),(0x7e0001,16)),((0x10104000,''),(0x10104000,'fresh'),(0x10104000,'evict'),(0x1c1f,'fresh'))):
  args=ch,pos,src,n,kind,refill,cases%4;a,b=run(1,*args),run(5,*args);assert a[:5]==b[:5],(args,a[1:],b[1:]);deltas.append((b[5]-a[5])/n);cases+=1
 # Fallback for unmapped/I/O/SRAM, page crossing, odd count, remap, VMAIN.
 for src,n,kind,remap,lo,hi in ((0x400000,32,0,0,0,1),(0x400000,32,0x0ffc,0,0,1),(0x401ff0,32,0x10104000,0,0,1),(0x400100,17,0x10104000,0,0,1),(0x400100,15,0x10104000,0,0,1),(0x400100,0,0x10104000,0,0,1),(0x400100,32,0x10104000,1,0,1),(0x400100,32,0x10104000,0,1,0),(0x400100,32,0x10104000,0,0,32)):
  c=Bus(mem.copy(),s,src,n,0,kind,'');c.pattern();c.regs[5]=1;c.regs[21]=0x3000;c.write(s['dmapx'],1,1);c.write(s['bbadx'],0x18,1);c.write(s['a1tbx'],src);c.write(s['dastbx'],n);c.write(s['vram_trans'],remap);c.write(s['vram_incl'],lo,1);c.write(s['vram_inch'],hi,1);c.execute(s['write_mdmaen'],stop=s['cpu_io'],max_steps=180);assert not c.polls and not c.reads
 print('MAPPED_PAIR_LINKED PASS',cases,'mode1 vs scalar mode5 with actual linked TLB refill/eviction; mean saved/byte',round(sum(deltas)/len(deltas),3))
if __name__=='__main__':test(sys.argv[1])
