#!/usr/bin/env python3
"""Exercise the actual linked palette producer lease across submit/skip boundaries.
Usage: test_palette_epoch_lifecycle.py scalar-base.elf candidate.elf
Both inputs are locally built ELF files of the same build configuration.
No game data, hardware, or private observer is required."""
import sys,json,hashlib
from test_palette_epoch_reuse import CPU,load_elf,values,begin,submit,fixed,changed,get,put,regions,flag,count_palette,token,sx32
words=[(i&31)|((i*7&31)<<5)|((i*13&31)<<10)for i in range(256)]
def arm(c,s,slot,skip=False):
 for n,v,w in [('cur_line',225,2),('vblank_line',225,1),('hvbjoy',128,1),('frame_done',0,1),('nmitimen',0,1),('brightness',16,1),('bg_mode',0,1),('stat_flags',0,1),('oam_count',0,1),('skipped_set',4 if skip else 0,1)]:
  put(c,s,n,v,w)
 if 'skip_emulate' in s: put(c,s,'skip_emulate',0,1)
 else: c.write(s['frame_count']-1,0xa5,1)
 src=c.read(s['sect_queues']+slot);c.memory.update(enumerate(bytes(64),src&0x1fffffff));put(c,s,'section_ptr',src+64)
def finish(c,s,slot):
 hi=(s['vram_table']+0x8000)&0xffff0000
 if 'pal_epoch_owner'in s:old=get(c,s,'pal_epoch_owner');prior=flag(c,s,slot)
 if 'suffix_submit_end'in s:extent=get(c,s,'suffix_submit_end')
 c.memory_writes.clear();q=c.steps
 c.execute(s['palette_ready'],stop=s['palette_ready']+8,max_steps=10000)
 assert c.regs[14]&0xffffffff==hi and c.regs[8]&0xffffffff==s['vram']
 if 'pal_epoch_owner'in s:
  assert get(c,s,'pal_epoch_owner')==0 and flag(c,s,slot)==(prior if old==token(s,slot)else 0)
  want=[(s['pal_epoch_owner']&0x1fffffff,4,0)]
  if old!=token(s,slot):want.append(((s['pal_epoch_flags']+slot)&0x1fffffff,4,0))
  if 'suffix_submit_end'in s:
   assert get(c,s,'suffix_submit_end')==(extent if old==token(s,slot)else 0)
   if old!=token(s,slot):want.append((s['suffix_submit_end']&0x1fffffff,4,0))
  assert c.memory_writes==want
 else:assert not c.memory_writes
 return c.steps-q
def ordinary(c,s,slot):
 arm(c,s,slot);c.pattern();c.execute(s['rsp_frame'],stop=s['palette_ready'],max_steps=40000)
 if 'suffix_submit_end'in s:assert get(c,s,'suffix_submit_end')==c.read(s['sect_queues']+slot)+128
 finish(c,s,slot)
 assert get(c,s,'queue_id',1)==slot^4
def vblank(c,s,slot,first=True):
 if first:put(c,s,'cur_line',224,2);put(c,s,'hvbjoy',0,1);c.pattern()
 c.execute(s['ppu_event'],stop=s['rsp_frame'],max_steps=1000)
 assert get(c,s,'cur_line',2)==(225 if first else 240) and c.regs[31]&0xffffffff==s['skip_frame'] and get(c,s,'queue_id',1)==slot
def return_vblank(c,s):
 c.execute(s['skip_frame'],stop=s['vcount_check'],max_steps=1000)
 assert get(c,s,'frame_done',1)==0
def setini_dupe(c,s,change):
 for i in change:
  changed(c,s,i,words[i]^0x7fff,'vblank')
  assert c.read(s['cgram']+2*i,2)==words[i]^0x7fff
 c.pattern();c.regs[5]=4;c.execute(s['write_setini'],max_steps=1000)
 assert get(c,s,'vblank_line',1)==240
 for f in range(226,240):
  c.execute(s['ppu_event'],stop=s['cpu_execute'],max_steps=1000)
  assert get(c,s,'cur_line',2)==f and get(c,s,'hvbjoy',1)&128
def case(base,candidate,stale,kind):
 A,sa=load_elf(base);B,sb=load_elf(candidate);a,b=CPU(dict(A)),CPU(dict(B));other=stale^4;details=[]
 for side,c,s in (('control',a,sa),('candidate',b,sb)):
  values(c,s,words)
  # Previous ordinary or accepted fixed; leave candidate valid1 or pending3.
  begin(c,s,stale);submit(c,s,stale,16);begin(c,s,stale)
  if kind=='fixed-old':fixed(c,s,stale)
  else:ordinary(c,s,stale)
  assert get(c,s,'queue_id',1)==other
  begin(c,s,other);submit(c,s,other,16)
  if kind=='fixed-old':
   # Warm nonzero mask in alternate slot; ensure stale old mask not reused.
   vals=words.copy();vals[4]^=0x7fff;values(c,s,vals)
  fixed_policy='fixed_frame_rate_count' in sb
  begin(c,s,other);arm(c,s,other,skip=kind=='skip-first' and(not fixed_policy or side=='candidate'));vblank(c,s,other)
  if kind=='skip-first' and not fixed_policy:
   c.execute(s['rsp_frame'],stop=s['skip_frame'],max_steps=40000)
   assert get(c,s,'queue_id',1)==other and get(c,s,'skip_emulate',1)==1
   if side=='candidate':assert get(c,s,'pal_epoch_owner')==0 and flag(c,s,other)==3
   vslot=other
  else:
   c.execute(s['rsp_frame'],stop=s['palette_ready'],max_steps=40000);finish(c,s,other);vslot=stale
   if fixed_policy:
    if 'skip_emulate' in s:assert get(c,s,'skip_emulate',1)==0
    else:assert c.read(s['frame_count']-1,1)==0xa5
  assert get(c,s,'queue_id',1)==vslot
  return_vblank(c,s);setini_dupe(c,s,(11,24,99,128,255))
  vblank(c,s,vslot,False)
  if side=='candidate':assert get(c,s,'pal_epoch_owner')==0
  c.memory_writes.clear();c.execute(s['rsp_frame'],stop=s['prepare_palette'],max_steps=40000)
  # Duplicate VBlank has no section_init between submits, hence only one
  # appended descriptor. Original fixed-subtract requires a visible run
  # beyond that extra descriptor, so this exact duplicate is scalar.
  assert (c.regs[4]&0xffffffff)-64==c.read(s['sect_queues']+vslot)
  c.execute(s['prepare_palette'],stop=s['palette_ready'],max_steps=40000);p=count_palette(c,s,vslot);finish(c,s,vslot)
  if side=='candidate':assert flag(c,s,vslot)==0
  details.append(dict(side=side,vslot=vslot,second_writes=p,legacy=hashlib.sha256(regions(c,s,vslot)[2]).hexdigest()))
 # Compare exact legacy and raw/canonical pair, not an original SNES claim.
 vslot=details[0]['vslot'];assert vslot==details[1]['vslot']
 assert regions(a,sa,vslot)==regions(b,sb,vslot) and details[0]['second_writes']==details[1]['second_writes']==510
 return dict(case=kind,prior_slot=stale,exact=True,details=details)
def boot_early(base,candidate,slot,kind):
 A,sa=load_elf(base);B,sb=load_elf(candidate);a,b=CPU(dict(A)),CPU(dict(B));rows=[]
 for side,c,s in (('control',a,sa),('candidate',b,sb)):
  values(c,s,words);put(c,s,'queue_id',slot,1);arm(c,s,slot)
  if kind=='boot-no-begin':
   if side=='candidate':assert get(c,s,'pal_epoch_owner')==0 and flag(c,s,slot)==2
   vblank(c,s,slot)
   c.execute(s['rsp_frame'],stop=s['palette_ready'],max_steps=40000);finish(c,s,slot)
   if side=='candidate':assert flag(c,s,slot)==0
  else:
   begin(c,s,slot);arm(c,s,slot);put(c,s,'cur_line',212,2);put(c,s,'hvbjoy',0,1);put(c,s,'stat_flags',0,1);put(c,s,'frame_done',0,1)
   c.pattern();c.regs[5]=128;c.regs[21]=sx32(100);c.execute(s['write_inidisp'],stop=s['rsp_submit'],max_steps=1000)
   assert get(c,s,'frame_done',1)==128
   c.execute(s['rsp_submit'],stop=s['palette_ready'],max_steps=40000);finish(c,s,slot)
   assert get(c,s,'queue_id',1)==slot^4
   # Later normal VBlank must take skip_frame; no duplicate from this early submission.
   put(c,s,'cur_line',224,2)
   c.execute(s['ppu_event'],stop=s['vcount_check'],max_steps=1000)
   assert get(c,s,'cur_line',2)==225 and get(c,s,'frame_done',1)==0 and get(c,s,'queue_id',1)==slot^4
  rows.append(dict(side=side,legacy=hashlib.sha256(regions(c,s,slot)[2]).hexdigest()))
 assert regions(a,sa,slot)==regions(b,sb,slot)
 return dict(case=kind,slot=slot,exact=True,details=rows)
def no_owner_fixed(base,candidate,slot):
 A,sa=load_elf(base);B,sb=load_elf(candidate);a,b=CPU(dict(A)),CPU(dict(B));results=[]
 for side,c,s in (('control',a,sa),('candidate',b,sb)):
  values(c,s,words);begin(c,s,slot);submit(c,s,slot,16)
  if side=='candidate':assert flag(c,s,slot)==1 and get(c,s,'pal_epoch_owner')==0
  # A synthetic no-owner accepted fixed descriptor fixture composes with
  # the actual duplicate path above: exercise original fixed acceptance
  # and real common finish, then next actual begin cold.
  put(c,s,'vblank_line',225,1);put(c,s,'brightness',16,1);put(c,s,'hcomp_cgram_event_count',3,2);put(c,s,'hcomp_cgram_event_overflow',0,1);put(c,s,'frame_done',0,1)
  for i in range(0,2048,8):c.write(s['vram']+i,0x0800080010001000,8)
  src=c.read(s['sect_queues']+slot)
  for i in (0,64):
   for off in range(0,64,8):c.write(src+i+off,0,8)
   c.write(src+i+38,(9<<11)|(14<<6)|(4<<1),2);c.write(src+i+55,2,1);c.write(src+i+56,0xb3001600);c.write(src+i+60,0x16084070 if i==0 else 0x160800e0)
  put(c,s,'section_ptr',src+192);c.pattern();c.regs[8],c.regs[13],c.regs[14]=0,slot,slot^4
  c.execute(s.get('submit_sections',s.get('skip_reset')),stop=s['palette_ready'],max_steps=20000)
  assert c.blob(src+38,2)==bytes(2) and c.blob(src+102,2)==bytes(2) # fixed accepted
  finish(c,s,slot)
  if side=='candidate':assert flag(c,s,slot)==0 and get(c,s,'pal_epoch_owner')==0
  results.append(hashlib.sha256(regions(c,s,slot)[2]).hexdigest())
  begin(c,s,slot)
  if side=='candidate':assert flag(c,s,slot)==4
  submit(c,s,slot,16)
 assert results[0]==results[1] and regions(a,sa,slot)==regions(b,sb,slot)
 return dict(case='no-owner-fixed-stale1-then-cold',slot=slot,exact=True,accepted_fixed=True,actual_common_finish=True,legacy_fixed_hashes=results)
def main(base,candidate):
 rows=[]
 for slot in (0,4):
  for kind in ('fixed-old','ordinary-old','skip-first'):
   rows.append(case(base,candidate,slot,kind))
  for kind in ('boot-no-begin','early-force-blank'):
   rows.append(boot_early(base,candidate,slot,kind))
  rows.append(no_owner_fixed(base,candidate,slot))
 assert len(rows)==12 and all(r['exact'] for r in rows)
 print(json.dumps(dict(scope='Linked PPU lifecycle differential; no physical timing',rows=rows,cases=len(rows),passed=True),indent=2))

if __name__=='__main__':
 main(sys.argv[1],sys.argv[2])