#!/usr/bin/env python3
"""Linked scalar-vs-epoch palette differential. No hardware timing claim."""
import random,sys,json
from pathlib import Path
from linked_cpu_regression import CPU,load_elf,sx32

def pack(x):return ((((x&31)<<11)|((x&0x3e0)<<1)|((x&0x7c00)>>9)|1)*0x0001000100010001)
def get(cpu,s,n,width=4):return cpu.read(s[n],width)
def put(cpu,s,n,value,width=4):cpu.write(s[n],value,width)
def ptrs(cpu,s,slot):return [cpu.read(s[k]+slot) for k in ('hcomp_cgram_base_queues','hcomp_raw_pal_queues','pal_queues')]
def regions(cpu,s,slot):return [cpu.blob(p,n)for p,n in zip(ptrs(cpu,s,slot),(512,2048,2048))]
def values(cpu,s,words):
 for j,x in enumerate(words):cpu.write(s['cgram']+2*j,x,2)
def count_palette(cpu,s,slot):
 ranges=[(p&0x1fffffff,(p&0x1fffffff)+n) for p,n in zip(ptrs(cpu,s,slot),(512,2048,2048))]
 return sum(any(lo<=((ad&0x1fffffff))<hi for lo,hi in ranges) for ad,size,v in cpu.memory_writes)
def token(s,slot):return (((s['pal_epoch_owner']+0x8000)&0xffff0000)+slot)&0xffffffff
def consume(cpu,s,slot):
 if 'pal_epoch_owner' in s:prior=get(cpu,s,'pal_epoch_owner');expected=token(s,slot);before=flag(cpu,s,slot)
 if 'suffix_submit_end' in s:extent=get(cpu,s,'suffix_submit_end')
 cpu.regs[13]=slot;cpu.regs[14]=sx32((s['vram_table']+0x8000)&0xffff0000);cpu.regs[31]=sx32(0xdead0000);q=len(cpu.memory_writes)
 cpu.execute(s['half_finish'],max_steps=30)
 assert cpu.regs[8]&0xffffffff==s['vram']
 if 'pal_epoch_owner' in s:
  assert get(cpu,s,'pal_epoch_owner')==0 and flag(cpu,s,slot)==(before if prior==expected else 0)
  want=[(s['pal_epoch_owner']&0x1fffffff,4,0)]
  if prior!=expected:want.append(((s['pal_epoch_flags']+slot)&0x1fffffff,4,0))
  if 'suffix_submit_end'in s:
   assert get(cpu,s,'suffix_submit_end')==(extent if prior==expected else 0)
   if prior!=expected:want.append((s['suffix_submit_end']&0x1fffffff,4,0))
  assert cpu.memory_writes[q:]==want
 else:assert len(cpu.memory_writes)==q
def begin(cpu,s,slot):
 put(cpu,s,'queue_id',slot,1);cpu.pattern();r=cpu.regs.copy();q=cpu.steps;cpu.memory_writes.clear();cpu.execute(s['hcomp_cgram_begin_frame'],max_steps=12000)
 assert cpu.regs[7]==r[7] and cpu.regs[16:24]==r[16:24] and cpu.regs[28:31]==r[28:31]
 assert get(cpu,s,'hcomp_cgram_event_count',2)==0 and get(cpu,s,'hcomp_cgram_event_overflow',1)==0
 if 'pal_epoch_owner' in s:assert get(cpu,s,'pal_epoch_owner')==token(s,slot)
 return cpu.steps-q,count_palette(cpu,s,slot)
def submit(cpu,s,slot,bright):
 cpu.pattern();cpu.regs[13]=slot;cpu.regs[8]=bright;cpu.regs[3]=sx32(ptrs(cpu,s,slot)[2]+0x7f8);cpu.regs[31]=sx32(s['update_dpal']-4);q=cpu.steps;cpu.memory_writes.clear()
 assert cpu.read(s['update_dpal']-4)==0x240e01fe
 cpu.execute(s['fixed_return'],stop=s['palette_ready'],max_steps=15000)
 consume(cpu,s,slot)
 return cpu.steps-q,count_palette(cpu,s,slot)
def fixed(cpu,s,slot):
 # Actual accepted fixed-subtraction fixture from test_mode1_layer_rows.
 put(cpu,s,'vblank_line',225,1);put(cpu,s,'brightness',16,1)
 put(cpu,s,'hcomp_cgram_event_count',3,2);put(cpu,s,'hcomp_cgram_event_overflow',0,1)
 put(cpu,s,'frame_done',0,1)
 for i in range(0,2048,8):cpu.write(s['vram']+i,0x0800080010001000,8)
 src=cpu.read(s['sect_queues']+slot)
 for i in (0,64):
  for off in range(0,64,8):cpu.write(src+i+off,0,8)
  cpu.write(src+i+38,(9<<11)|(14<<6)|(4<<1),2)
  cpu.write(src+i+55,2,1);cpu.write(src+i+56,0xb3001600)
  cpu.write(src+i+60,0x16084070 if i==0 else 0x160800e0)
 put(cpu,s,'section_ptr',src+192)
 before=regions(cpu,s,slot)
 cpu.pattern();cpu.regs[8],cpu.regs[13],cpu.regs[14]=0,slot,slot^4
 q=cpu.steps;cpu.memory_writes.clear()
 # Compare from the same call in both images. The historical renderer
 # had four extra instructions for its frame counter before this point.
 entry=s['submit_sections'] if 'submit_sections' in s else s['skip_reset']+16
 assert cpu.read(entry)==(0x0c000000|((s['fold_black_main']>>2)&0x03ffffff))
 cpu.execute(entry,stop=s['palette_ready'],max_steps=20000)
 assert get(cpu,s,'queue_id',1)==slot^4
 assert cpu.blob(src+38,2)==bytes(2) and cpu.blob(src+102,2)==bytes(2)
 assert regions(cpu,s,slot)[:2]==before[:2]
 consume(cpu,s,slot)
 return cpu.steps-q,count_palette(cpu,s,slot)
def flag(cpu,s,slot):return cpu.read(s['pal_epoch_flags']+slot)
def changed(cpu,s,idx,value,phase):
 put(cpu,s,'cgadd',idx*2+1,2);put(cpu,s,'cg_lsb',value&255,1);put(cpu,s,'hvbjoy',0x80 if phase=='vblank'else 0,1);put(cpu,s,'frame_done',int(phase=='closed'),1)
 if phase=='overflow':put(cpu,s,'hcomp_cgram_event_count',0x6000,2)
 cpu.pattern();cpu.regs[5]=value>>8;cpu.execute(s['write_cgdata'],stop=s['update_fill'] if idx==0 else 0xdead0000)

def main(base,cand):
 A,sa=load_elf(base);B,sb=load_elf(cand);a,b=CPU(A),CPU(B);rng=random.Random(104);n=0;results=[]
 assert sb['pal_epoch_flags']==sb['oam_count']+2 and sb['pal_epoch_flags']+8<=sb['vram_trans'];assert get(b,sb,'pal_epoch_flags',8)==0x0000000200000002 and get(b,sb,'pal_epoch_owner')==0
 # Boot can submit queue0 without ever running begin. Raw zeros are not alpha1.
 for c,s in ((a,sa),(b,sb)):
  assert c.blob(ptrs(c,s,0)[1],2048)==bytes(2048);submit(c,s,0,16)
 assert regions(a,sa,0)==regions(b,sb,0) and flag(b,sb,0)==0
 for c,s in ((a,sa),(b,sb)):begin(c,s,0)
 assert regions(a,sa,0)==regions(b,sb,0) and regions(b,sb,0)[1]==bytes.fromhex('0001000100010001')*256
 for c,s in ((a,sa),(b,sb)):submit(c,s,0,16)
 assert flag(b,sb,0)==1 and regions(a,sa,0)==regions(b,sb,0)
 put(b,sb,'pal_epoch_flags',2); assert flag(b,sb,0)==2
 def init(slot,words):
  for c,s in ((a,sa),(b,sb)):
   values(c,s,words);z=ptrs(c,s,slot)[2];c.write(z,0x123456789abcdef0,8)
  before=regions(a,sa,slot);aa=begin(a,sa,slot);bb=begin(b,sb,slot);assert regions(a,sa,slot)==regions(b,sb,slot);assert flag(b,sb,slot)==4
  assert regions(b,sb,slot)[2]==before[2]
  x=submit(a,sa,slot,16);y=submit(b,sb,slot,16);assert regions(a,sa,slot)==regions(b,sb,slot);assert flag(b,sb,slot)==1
  assert b.read(ptrs(b,sb,slot)[2],8)==0x123456789abcdef0
 def turn(slot,words,bright=16):
  nonlocal n
  other=regions(b,sb,slot^4);oldflag=flag(b,sb,slot^4)
  for c,s in ((a,sa),(b,sb)):values(c,s,words)
  oldlegacy=regions(b,sb,slot)[2]
  aa=begin(a,sa,slot);bb=begin(b,sb,slot);assert regions(a,sa,slot)[:2]==regions(b,sb,slot)[:2]
  assert regions(b,sb,slot)[2]==oldlegacy # Never mutate legacy at earlier boundary.
  x=submit(a,sa,slot,bright);y=submit(b,sb,slot,bright);assert regions(a,sa,slot)==regions(b,sb,slot),(slot,bright,n)
  assert regions(b,sb,slot^4)==other and flag(b,sb,slot^4)==oldflag
  assert flag(b,sb,slot)==(1 if bright==16 else 0)
  assert b.read(ptrs(b,sb,slot)[2],8)==0x123456789abcdef0
  n+=1;return (aa[0]+x[0],bb[0]+y[0],aa[1]+x[1],bb[1]+y[1])
 words=[[rng.randrange(32768)for _ in range(256)]for _ in range(2)]
 for i in range(2):init(i*4,words[i])
 # Every possible group density, both queue slots; partial/entry0/last/bit15 changes.
 for i in range(2):
  slot=i*4
  for density in range(65):
   v=words[i].copy();groups=rng.sample(range(64),density)
   for group in groups:
    j=group*4+rng.randrange(4);v[j]^=1+rng.randrange(0x7fff)
   result=turn(slot,v);words[i]=v
   if density in (0,2,3,5,7,9,14,32,64):results.append(dict(slot=slot,changed_groups=density,base_steps=result[0],candidate_steps=result[1],base_writes=result[2],candidate_writes=result[3]))
  # Exact unchanged masked colors despite bit15 contamination are conservatively rewritten.
  v=[x^0x8000 for x in words[i]];turn(slot,v);words[i]=v
  for bright in range(16):
   turn(slot,words[i],bright);assert flag(b,sb,slot)==0
   turn(slot,words[i],16);assert flag(b,sb,slot)==1
  # Skipped producer with pending changed groups must become cold before reuse.
  for z,j in enumerate((0,255,73)):
   v=words[i].copy();v[j]^=0x3e0
   oldlegacy=regions(b,sb,slot)[2]
   values(a,sa,v);values(b,sb,v);begin(a,sa,slot);begin(b,sb,slot);assert flag(b,sb,slot)==(3 if z==0 else 4);assert regions(b,sb,slot)[2]==oldlegacy;words[i]=v
  turn(slot,words[i]);
  # VBlank/closed writes must NOT invalidate the currently handed witness.
  for phase in ('vblank','closed'):
   idx=99;v=words[i][idx]^0x001f
   for c,s in ((a,sa),(b,sb)):changed(c,s,idx,v,phase)
   assert flag(b,sb,slot)==1;words[i][idx]=v
   turn(slot,words[i])
  # Changed active and overflow invalidate, identical active writes do not.
  for phase in ('active','overflow'):
   words[i][4]^=0x100
   for c,s in ((a,sa),(b,sb)):values(c,s,words[i]);begin(c,s,slot)
   assert flag(b,sb,slot)==3
   idx=128;v=words[i][idx]^0x0100
   changed(a,sa,idx,v,phase);changed(b,sb,idx,v,phase);assert flag(b,sb,slot)==2
   # Original normal conversion must execute instead of using prepared TLUT.
   x=submit(a,sa,slot,16);y=submit(b,sb,slot,16);assert regions(a,sa,slot)==regions(b,sb,slot);assert flag(b,sb,slot)==0
   # RSP may have mutated old raw shadow; invalid start must rebuild it.
   for c,s in ((a,sa),(b,sb)):c.write(ptrs(c,s,slot)[1]+idx*8,pack(v),8)
   words[i][idx]=v;turn(slot,words[i])
  # Fixed accepted preserves pending even for mask zero; next actual begin
  # on this slot is cold, regardless of intervening alternate-slot mask.
  words[i]=[x&0x7fff for x in words[i]]
  turn(slot,words[i])
  for density in (0,1,64):
   v=words[i].copy()
   for g in range(density):v[g*4]^=0x7fff
   for c,s in ((a,sa),(b,sb)):values(c,s,v);begin(c,s,slot)
   assert flag(b,sb,slot)==3 and get(b,sb,'pal_epoch_mask',8)==(1<<density)-1,(slot,density,flag(b,sb,slot),hex(get(b,sb,'pal_epoch_mask',8)))
   x=fixed(a,sa,slot);y=fixed(b,sb,slot)
   assert y[0]==x[0]+4 and y[1]==x[1] and flag(b,sb,slot)==3 and regions(a,sa,slot)==regions(b,sb,slot)
   other=slot^4
   w=words[i^1].copy();w[255]^=0x2
   turn(other,w);words[i^1]=w
   for c,s in ((a,sa),(b,sb)):values(c,s,v);begin(c,s,slot)
   assert flag(b,sb,slot)==4 and regions(a,sa,slot)==regions(b,sb,slot)
   submit(a,sa,slot,16);submit(b,sb,slot,16)
   assert flag(b,sb,slot)==1 and regions(a,sa,slot)==regions(b,sb,slot)
   words[i]=v;n+=1
  # Cold fixed accepted leaves cold; boot no-begin flag2 stays invalid.
  for invalid in (0,2):
   put(b,sb,'pal_epoch_flags',invalid,4) if slot==0 else b.write(sb['pal_epoch_flags']+slot,invalid)
   x=fixed(a,sa,slot);y=fixed(b,sb,slot)
   assert y[0]==x[0]+5+int('suffix_submit_end'in sb) and y[1]==x[1] and flag(b,sb,slot)==0 and regions(a,sa,slot)==regions(b,sb,slot)
   turn(slot,words[i])
  # Warm empty skip repeated: next begin cold even when mask is zero.
  for c,s in ((a,sa),(b,sb)):values(c,s,words[i]);begin(c,s,slot)
  assert flag(b,sb,slot)==3 and get(b,sb,'pal_epoch_mask',8)==0
  for c,s in ((a,sa),(b,sb)):begin(c,s,slot)
  assert flag(b,sb,slot)==4
  turn(slot,words[i])
  # Explicit marker overflow at normal return must invalidate.
  for c,s in ((a,sa),(b,sb)):begin(c,s,slot);put(c,s,'hcomp_cgram_event_overflow',1,1)
  submit(a,sa,slot,16);submit(b,sb,slot,16);assert regions(a,sa,slot)==regions(b,sb,slot);assert flag(b,sb,slot)==0
  turn(slot,words[i]);
  # Unexpected witness cannot bypass the original conversion.
  for invalid in (0,1,2,3,4,5,0xffffffff):
   b.write(sb['pal_epoch_flags']+slot,invalid);submit(a,sa,slot,16);submit(b,sb,slot,16);assert flag(b,sb,slot)==0 and regions(a,sa,slot)==regions(b,sb,slot)
  # No-owner accepted fixed must invalidate even stale valid1.
  b.write(sb['pal_epoch_flags']+slot,1);x=fixed(a,sa,slot);y=fixed(b,sb,slot);assert y[0]==x[0]+5+int('suffix_submit_end'in sb) and flag(b,sb,slot)==0 and regions(a,sa,slot)==regions(b,sb,slot)
 print(json.dumps(dict(scope='linked instructions and transactions, not native timing',cases=n,result=results),indent=2))
if __name__=='__main__':main(sys.argv[1],sys.argv[2])
