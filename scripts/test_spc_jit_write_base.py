if __name__ == "__main__":
    from pathlib import Path
    import sys, json, collections
    from linked_cpu_regression import CPU,load_elf
    # Real guest store instructions: warm blocks must dispatch actual compiled helper.
    # No model timing claims: report actual executed host instruction counts.
    base=Path(sys.argv[1]);cand=Path(sys.argv[2]);A=load_elf(base);B=load_elf(cand)
    scenarios=[]
    for addr in (0,1,0x3f,0x40,0xef,0xf0,0xf1,0xf2,0xf3,0xf4,0xf5,0xf6,0xf7,0xf8,0xf9,0xfa,0xfb,0xfc,0xfd,0xfe,0xff,0x100,0x1f0,0x1234,0x8000,0xffbf,0xffc0,0xffff):
     for value in (0,0x31,0xff):
      # MOV A,#value ; MOV !abs,A ; BRA +0. Write memory and side effects.
      if addr in (0xf1,0xfa,0xfb,0xfc):continue # timer/control specific existing tests; explicit later direct fast differential.
      scenarios.append((addr,value, bytes([0xe8,value,0xc5,addr&255,addr>>8,0x2f,0])))
    def dispatch(image,addr,value,code):
     mem,s=image;c=CPU(mem.copy());guest=0x4000
     c.write(s['apu_clock'],21,1);c.write(s['apu_map']+0x3ff,0,1);c.write(s['apu_count'],guest,2)
     c.write(s['apu_ram']+addr,0xa5,1)
     c.write(s['apu_control'],0,1);c.write(s['apu_cycle1'],0,4);c.write(s['apu_cycle2'],0,4)
     for n,b in enumerate(code):c.write(s['apu_ram']+guest+n,b,1)
     visited=[]
     helper=s.get('apu_write8_jit',s['apu_write8']);observe=lambda m:visited.append((m.regs[4],m.regs[5],m.regs[3]&0xffffffff))
     def go():
      start=c.steps;c.before_instruction[helper]=observe;c.pattern();c.regs[19],c.regs[7]=1000000,0;c.write(s['apu_count'],guest,2);c.execute(s['apu_execute'],stop=s['cpu_execute']);return c.steps-start
     go();visited.clear();before=c.steps;steps=go();assert len(visited)==1 and visited[0][:2]==(addr,value),visited;assert visited[0][2]==s['apu_count'];assert c.read(s['apu_count'],2)==guest+len(code);assert c.read(s['apu_ram']+addr,1)==value
     fields={'apu_count':2,'apu_reg_x':1,'apu_reg_y':1,'apu_accum':1,'apu_stack':1,'apu_flags':1,'apu_clock':1,'apu_timers':3,'apu_tmdivs':3,'apu_tmouts':3,'apu_inputs':4,'apu_outputs':4,'apu_control':1,'apu_cycle1':4,'apu_cycle2':4,'apu_ocycles':12,'dsp_regs':128,'apu_ram':65536,'jit_tags':4096}
     return {k:c.blob(s[k],n)for k,n in fields.items()},c.regs[19],steps
    out=[]
    for addr,value,code in scenarios:
     a,ac,ast=dispatch(A,addr,value,code);b,bc,bst=dispatch(B,addr,value,code);assert a==b and ac==bc,(addr,value,[k for k in a if a[k]!=b[k]],ac,bc);assert ast-bst==1,(addr,value,ast,bst);out.append([hex(addr),value,ast,bst])
    print('PASS genuine generated warm-store paths',len(out),'1 host instruction removed each; exact guest state, cycle debt, APU RAM, tags, DSP and I/O fields')
    Path('warm-write-differential.json').write_text(json.dumps({'cases':out,'scope':'linked executed host steps; not native timing','saved_each':1},indent=2)+'\n')
