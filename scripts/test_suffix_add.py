#!/usr/bin/env python3
"""Exercise the linked guarded full-add suffix with synthetic section descriptors only."""
import sys,json
from linked_cpu_regression import CPU, load_elf

def cpu_cases(elf):
    mem,sym=load_elf(elf)
    fields=dict(frame_done=(0,1),layer_set=(0,1),vblank_line=(225,1),
                fb_border=(8,1),brightness=(16,1),hcomp_cgram_event_overflow=(0,1))
    live={4:0x13579bdf,12:0x11223344,14:0x55667788}
    candidate='suffix_submit_end'in sym
    mask=0x1fffffff
    # Monitor actual descriptor/event reads, not arbitrary synthetic output.
    class GuardCPU(CPU):
        def __init__(self,m):
            super().__init__(m);self.monitor=False;self.owner_reads=[]
        def read(self,address,size=4):
            p=address&mask
            if self.monitor:
                for lo,hi in self.tracked:
                    if lo<=p<hi:
                        self.owner_reads.append((p,size))
                        assert any(a<=p and p+size<=b for a,b in self.allowed),(hex(p),size,self.allowed)
            return super().read(address,size)
    def fixture(side,count):
        c=GuardCPU(dict(mem));c.allow_rcp_writes=True
        for k,(v,n)in fields.items():c.write(sym[k],v,n)
        c.write(sym['queue_id'],side^4,1)
        c.write(sym['hcomp_cgram_event_count'],count+1,2)
        q=c.read(sym['sect_queues']+side);e=c.read(sym['hcomp_cgram_event_queues']+side)
        c.write(sym['hcomp_cgram_event_ptr'],e+4*(count+1))
        if candidate:c.write(sym['suffix_submit_end'],q+64*(count+1))
        # Rows 0..count-2 strictly increase, final ends224, open end0.
        for i in range(count+1):
            a=q+64*i
            for j in range(64):c.write(a+j,0,1)
            if i==count:continue
            c.write(a+52,2 if i==count-1 else 0)
            c.write(a+56,0x24130400 if i==count-1 else 0x00130400)
            c.write(a+60,8,2)
            c.write(a+62,0x40 if i==0 else 0,1)
            c.write(a+63,224 if i==count-1 else i,1)
        for i in range(count+1):c.write(e+4*i,((i*7919+1)&0xffff)<<16|0x8000)
        # Distinct unread stale tails of this queue and the other queue.
        c.write(q+64*(count+1),0xdeadbeef)
        c.write(e+4*(count+1),0xfeedface)
        other=c.read(sym['sect_queues']+(side^4));oe=c.read(sym['hcomp_cgram_event_queues']+(side^4))
        c.write(other+56,0x24130400);c.write(other+62,224,2);c.write(oe,0x00018000)
        for k,v in live.items():c.regs[k]=v
        c.regs[13]=side
        c.tracked=[(x&mask,(x&mask)+n)for x,n in ((q,0x5000),(other,0x5000),(e,0x18000),(oe,0x18000))]
        c.allowed=[(q&mask,(q&mask)+64*(count+1)),(e&mask,(e&mask)+4*(count+1))]
        c.memory_writes.clear();return c,q,e
    def check_live(c,side):
        assert all(c.regs[k]==v for k,v in live.items())and c.regs[13]==side
    def guard(c,side,accepted):
        stop=sym['suffix_add_commit'if accepted else'suffix_add_reject'];c.monitor=True;before=c.steps
        assert c.execute(sym['suffix_add_install'],stop=stop,max_steps=20000)=='return'
        assert not c.memory_writes and not c.cache_ops and not c.cp_writes;check_live(c,side)
        return c.steps-before
    accepts=rejects=0;cost=[]
    for side in (0,4):
        for count in ((3,5,9,31,32,33,224,225)if candidate else(3,5,9,31,32)):
            c,q,e=fixture(side,count);steps=guard(c,side,True)
            c.monitor=False;before=c.steps
            assert c.execute(sym['suffix_add_commit'],stop=sym['update_menu'],max_steps=20000)=='return'
            a=q&mask;expected=[]
            for i in range(count-1):expected.extend([(a+i*64+57,1,0),(a+i*64+61,1,1)])
            expected.extend([(a+(count-1)*64+57,1,0x17),(a+(count-1)*64+58,1,0)])
            assert c.memory_writes[:len(expected)]==expected
            assert c.memory_writes[len(expected):]==[(0x04000f40,4,sym['rsp_clip_text_start']),(0x04000de8,4,0x0646c0d8),(0x04000dec,4,0xf0808109),(0x04000df0,4,0x08824948),(0x04000df4,4,0x83ff0000)]
            assert c.read(q+64*(count+1))==0xdeadbeef and c.read(e+4*(count+1))==0xfeedface
            check_live(c,side);accepts+=1;cost.append(dict(side=side,count=count,case='admitted',guard_instructions=steps,commit_instructions=c.steps-before))
        for count in ((0,1,2,226,319)if candidate else(2,33)):
            c,q,e=fixture(side,count);steps=guard(c,side,False);rejects+=1;cost.append(dict(side=side,count=count,case='count_rejected',guard_instructions=steps))
        count=5;c,q,e=fixture(side,count);mutations=[(sym[k],v^1,n)for k,(v,n)in fields.items() if k!='layer_set' or 'fixed_suffix_order' not in sym]
        if 'fixed_suffix_order' in sym:
            for marker in range(256):
                m,mq,me=fixture(side,count);m.write(sym['layer_set'],marker,1);m.memory_writes.clear();guard(m,side,True)
        mutations +=[(sym['hcomp_cgram_event_count'],v,2)for v in(0,1,2,34,65535)]
        for i in range(count):
            a=q+i*64
            for off in(36,37,38,39,40,41,52,53,54,55,56,57,58,59,60,61):mutations.append((a+off,c.read(a+off,1)^1,1))
        mutations.extend([(q+63,1,1),(q+62,0,1),(q+64+63,0,1),(q+128+63,1,1),
                          (q+3*64+62,0x20,1),(q+4*64+62,1,1),(q+4*64+63,223,1)])
        if candidate:
            mutations.extend([(sym['queue_id'],v,1)for v in(side,2,255)])
            mutations.extend([(sym['suffix_submit_end'],v,4)for v in(0,q,q+1,q+5*64,q+7*64,q+0x5000,q+0x8000,c.read(sym['sect_queues']+(side^4))+6*64)])
            mutations.extend([(sym['hcomp_cgram_event_ptr'],v,4)for v in(0,e,e+23,e+28,e+0x18000,c.read(sym['hcomp_cgram_event_queues']+(side^4))+24)])
            mutations.extend([(e+i*4+2,v,2)for i in range(count+1)for v in(0,0x7f8,0x8001,0xffff)])
            mutations.extend([(q+5*64+63,224,1),(q+4*64+63,0,1),(q+128+63,224,1)])
        for off,v,n in mutations:
            c,q,e=fixture(side,count);c.write(off,v,n);c.memory_writes.clear();guard(c,side,False)
            c.monitor=False;c.execute(sym['suffix_add_reject'],stop=sym['clip_frame'],max_steps=20);assert not c.memory_writes;check_live(c,side);rejects+=1
        if candidate:
            for badside in(1,2,8,0xffffffff):
                c,q,e=fixture(side,count);c.regs[13]=badside;guard(c,badside,False);rejects+=1
            # Near-qualifying long prefix and late marker failure are bounded,
            # do not mutate anything, and cannot read uninitialized tails.
            for cnt in(33,225):
                for name,addr,val,size in [('late_prefix',(cnt-2)*64+56,0xffffffff,4),('terminal',(cnt-1)*64+63,223,1),('last_marker',(cnt)*4+2,0x7f8,2)]:
                    c,q,e=fixture(side,cnt);c.write((e if name=='last_marker'else q)+addr,val,size);c.memory_writes.clear();steps=guard(c,side,False);rejects+=1;cost.append(dict(side=side,count=cnt,case=name,guard_instructions=steps))
    print(f'SUFFIX_GUARD_LINKED PASS {accepts} accepts / {rejects} read-only rejections')
    print(json.dumps(dict(accepts=accepts,rejects=rejects,cost=cost,scope='Architectural instruction counts, not N64 elapsed timing')))

def rsp_cases(elf):
    mem,sym=load_elf(elf)
    entry=sym['sum_range_ready']-48
    assert int.from_bytes(bytes(mem.get((entry&0x1fffffff)+i,0)for i in range(4)),'big')==0x94080de8
    n=0
    for marker in (0x0646,0x0680,0x0949,0):
        for start in range(1,224):
            c=CPU(dict(mem))
            c.regs[9]=0xf2300+8*560+24;c.regs[10]=0x180000+8*560+24
            c.regs[11]=224;c.regs[26]=start;c.regs[27]=224
            c.write(0xde8,marker,2);c.memory_writes.clear()
            assert c.execute(entry,stop=sym['sum_range_ready'],max_steps=30)=='return'
            ofs=start*560 if marker==0x0646 else 0
            assert c.regs[9]==0xf2300+8*560+24+ofs and c.regs[10]==0x180000+8*560+24+ofs
            assert c.regs[11]==(224-start if marker==0x0646 else 224) and not c.memory_writes
            c.regs[25]=0x80012340
            assert c.execute(sym['sum_end'],stop=0x80012340,max_steps=20)=='return'
            assert c.regs[11]==(3 if marker==0x0646 else 2)
            assert c.regs[2]==(0x47 if marker==0x0646 else 0x46) and not c.memory_writes
            n+=1
    print(f'SUFFIX_RSP_RANGE_LINKED PASS {n} range/return cases')
if __name__=='__main__':
    cpu_cases(sys.argv[1])
    rsp_cases(sys.argv[2])
