#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Differentially check the linked DSP1 paired-read dispatch against scalar reads."""
from pathlib import Path
import sys,json,itertools,hashlib
from linked_cpu_regression import CPU, load_elf, sx32, MASK32
# Run against a supplied linked candidate ELF. The scalar oracle restores
# exactly the old tlbl_unk unconditional branch in a private memory copy.
# No real ROM or hardware required; all inputs below are synthetic.
import argparse
DREF=['cmd_func','cmd_count','dsp1_sr','dsp1_dr','sr_toggle','input_buf','output_buf','matrix_a','matrix_b','matrix_c','les','les_c','les_e','aas_sin','aas_cos','azs_sin','azs_cos','azsc_sin','azsc_cos','azs_sec1c','azs_sec1e','azs_sec2c','azs_sec2e','v_offset','center_x','center_y','center_z','center_zc','center_ze','global_x','global_y','global_z','normal_x','normal_y','normal_z','vert_x','vert_y','vert_z','hori_x','hori_y'];sizes=[4,4,2,2,1,16,16,18,18,18]+[2]*(len(DREF)-10)

def trap(c,s,addr,pc,bd):
 c.cp[8]=addr;c.cp[14]=pc;c.cp[13]=8|(0x80000000 if bd else 0);c.cp[12]|=2
 # Actual linked TLB handler (not architectural exception vector boilerplate).
 assert c.execute(s['tlbl_exception'])=='eret'
 return c.cp[14]

def run(mem,s,site,addr,phase,tog,cmd,counts,bd,io_disable,mapped,bad_s0,dr=0x1234,direct=False):
 c=CPU(dict(mem));c.cp[0]=3;c.cp[10]=0;c.cp[5]=0;c.pattern(7);c.regs[16]=sx32(addr+int(bad_s0));c.regs[21]=sx32(0x1234);c.write(s['dsp1_sr'],phase,2);c.write(s['dsp1_dr'],dr,2);c.write(s['sr_toggle'],tog,1);c.write(s['cmd_func'],s[cmd]);c.write(s['cmd_count'],counts);c.write(s['io_disable'],io_disable,1)
 for i in range(8):c.write(s['output_buf']+2*i,0x81ab+i*0x142,2);c.write(s['input_buf']+2*i,0x4000+i*0x10,2)
 c.write(s['memory_map']+4*(addr>>13),mapped);c.write(s['memory_map']+4*((addr+1)>>13),mapped);c.memory_writes=[]
 p=s[site]
 if direct:
  assert site=='cpu_lda16' and not (mapped or io_disable or bad_s0 or bd)
  c.regs[2]=addr&0xffff
  k=s['dsp1_pair_data']
  assert c.execute(s['cpu_lda16_abs'],stop=k,max_steps=48)=='return'
  assert not c.cp_writes and not c.memory_writes
  c.enforce_hilo_spacing=True
 else:
  k=trap(c,s,addr,p,bd)
 chosen=k in [s.get('dsp1_pair_data'),s.get('dsp1_pair_status')];
 if mapped:
  return dict(mapped=True,selected=k,cp=c.cp.copy(),cp_writes=c.cp_writes,regs=[r for i,r in enumerate(c.regs)if i not in(26,27)],writes=c.memory_writes,steps=c.steps)
 assert c.execute(k,stop=p+4 if not chosen else p+16,max_steps=2500)=='return' if not(chosen and k==s.get('dsp1_pair_data') and phase&0x1400) else True
 # The selected pair-data helper may deliberately fall back to the original low-byte handler.
 # For that case, actual low return is p+4; fixed branch choice is determined by original SR.
 # Handle explicitly rather than pretending a selected helper necessarily fuses.
 if chosen and k==s.get('dsp1_pair_data') and phase&0x1400:
  assert c.execute(k,stop=p+4,max_steps=2500)=='return';chosen=False
 if not chosen:
  assert c.execute(p+4,stop=p+12,max_steps=10)=='return';k=trap(c,s,addr+1,p+12,False);assert c.execute(k,stop=p+16,max_steps=2500)=='return'
 assert c.execute(p+16,stop=p+24,max_steps=6)=='return'
 return dict(mapped=False,selected=chosen,registers=[r for i,r in enumerate(c.regs)if i not in(26,27)],hi=c.hi,lo=c.lo,writes=c.memory_writes,dsp={n:c.read(s[n],z)for n,z in zip(DREF,sizes)},steps=c.steps,cp={i:v for i,v in c.cp.items()if i not in (8,14,13)},cp_writes=[(i,v)for i,v in c.cp_writes if i!=14])

def main():
    p=argparse.ArgumentParser();p.add_argument('elf',type=Path);args=p.parse_args()
    out={};
    for f in (str(args.elf),):
     C,sc=load_elf(args.elf);A=dict(C);sa=dict(sc)
     dest=sc['dsp1_read_pair_dispatch']&0x0fffffff;start=sc['tlbl_unk'];end=sc['tlbl_skip'];jword=0x08000000|(dest>>2)
     sites=[x for x in range(start,end,4)if CPU(C).read(x)==jword];assert len(sites)==1 and CPU(C).read(sites[0]+4)==0
     hook=sites[0];off=(sc['tlbl_ret']-(hook+4))//4;assert -32768<=off<=32767
     CPU(A).write(hook,0x10000000|(off&65535)); words=lambda m,p:[int.from_bytes(bytes(m[(p&MASK32&0x1fffffff)+i+j]for j in range(4)),'big')for i in range(0,24,4)];sig=[0x92020000,0x22b5fff0,0x00403025,0x92020001,0x00021200,0x00461025]
     for n in ('cpu_lda16','cpu_bit16m'):assert words(A,sa[n])==words(C,sc[n])==sig
     # Compare the exception-free data port to both scalar reads.
     for addr,phase,cmd,countword in itertools.product(
         (0x206000,0xa06ffe,0x308000,0x3f8ffe), (0x8000,0x9000,0x8400,0x9400),
         ('dsp1_multip','dsp1_raster'), (1,4,0x10001,0x20001)):
      case=('cpu_lda16',addr,phase,1,cmd,countword,False,0,0,False)
      slow=run(A,sa,*case)
      direct=run(C,sc,*case,direct=True)
      assert all(v==slow[k] for k,v in direct.items() if k not in ('steps','selected')),case
     count=0; gains={};diff=[]
     for site,addr,phase,tog,cmd,countword in itertools.product(('cpu_lda16','cpu_bit16m'),(0x206000,0x207000,0x208000,0x20a000,0x20e000),(0x8000,0x9000,0x8400),(0,1),('dsp1_multip',),(0,1,2,4,0x10001,0x20001)):
      # DRC1 reads use the current DR=0x1234 => valid command 0x34 (gyroscope).
      # Only first byte triggers command; subsequent low phase is ordinary.
      try:a=run(A,sa,site,addr,phase,tog,cmd,countword,False,0,0,False);b=run(C,sc,site,addr,phase,tog,cmd,countword,False,0,0,False)
      except AssertionError as e:print('ERROR',f,site,hex(addr),hex(phase),tog,cmd,hex(countword),e);raise
      for k in a:
       if k not in('steps','selected') and a[k]!=b[k]:print('DIFF',f,site,hex(addr),hex(phase),tog,hex(countword),k,a[k] if k not in('registers','writes','dsp')else str(a[k])[:300],b[k] if k not in('registers','writes','dsp')else str(b[k])[:300]);raise SystemExit(1)
      name='eligible' if b['selected'] else 'fallback';gains.setdefault(name,[]).append(a['steps']-b['steps']);count+=1
     extra=0; rejects=0
     for site,addr,phase,tog,cmd,countword,bd,io,mapped,bad,dr in [
      *[(site,0x200000+off,phase,tog,'dsp1_multip',4,False,0,0,False,0x1234)for site,off,phase,tog in itertools.product(('cpu_lda16','cpu_bit16m'),(0x5fff,0x6fff,0x7fff,0x9fff,0xdfff,0xefff,0xffff),(0x8000,0x9000),(0,1))],
      *[(site,0x206000,phase,tog,'dsp1_multip',4,bd,io,mapped,bad,0x1234)for site,phase,tog,(bd,io,mapped,bad) in itertools.product(('cpu_lda16','cpu_bit16m'),(0x8000,0x9000),(0,1),((True,0,0,False),(False,1,0,False),(False,0,0x1b,False),(False,0,0,True)))],
      *[(site,0x206000,0x8000,0,'dsp1_raster',n,False,0,0,False,dr) for site,n,dr in itertools.product(('cpu_lda16','cpu_bit16m'),(0,1,2,4),(0x8000,0x1234))]
     ]:
      a=run(A,sa,site,addr,phase,tog,cmd,countword,bd,io,mapped,bad,dr);b=run(C,sc,site,addr,phase,tog,cmd,countword,bd,io,mapped,bad,dr)
      for k in a:
       if k not in('steps','selected') and a[k]!=b[k]:print('EXTRA DIFF',f,site,hex(addr),hex(phase),tog,hex(countword),k);raise SystemExit(1)
      if bd or io or mapped or bad or addr&0xfff==0xfff:
       if not mapped:assert not b['selected']
       rejects+=1
      extra+=1
     print(f,count,extra,rejects,{k:(min(v),max(v),sum(v)/len(v))for k,v in gains.items()});out[f]={'cases':count,'extra_cases':extra,'rejection_cases':rejects,'linked_steps_saved':{k:[min(v),max(v),sum(v)/len(v)]for k,v in gains.items()}}
    print(json.dumps(out,indent=2))


if __name__ == "__main__":
    main()
