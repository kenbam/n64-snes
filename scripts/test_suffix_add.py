#!/usr/bin/env python3
"""Exercise the linked guarded full-add suffix with synthetic section descriptors only."""
import sys
from linked_cpu_regression import CPU, load_elf

def cpu_cases(elf):
    mem, sym = load_elf(elf)
    fields = dict(frame_done=(0,1), layer_set=(0,1), vblank_line=(225,1),
                  fb_border=(8,1), brightness=(16,1), hcomp_cgram_event_overflow=(0,1))
    live = {4:0x13579bdf, 12:0x11223344, 14:0x55667788}
    def fixture(side, count):
        c=CPU(dict(mem)); c.allow_rcp_writes=True
        for k,(v,n) in fields.items(): c.write(sym[k],v,n)
        c.write(sym['hcomp_cgram_event_count'],count+1,2)
        q=c.read(sym['sect_queues']+side)
        for i in range(count):
            a=q+64*i
            for j in range(64): c.write(a+j,0,1)
            c.write(a+52,2 if i==count-1 else 0)
            c.write(a+56,0x24130400 if i==count-1 else 0x00130400)
            c.write(a+60,8,2)
            c.write(a+62,0x40 if i==0 else 0,1)
            c.write(a+63,224 if i==count-1 else i*224//count,1)
        for k,v in live.items(): c.regs[k]=v
        c.regs[13]=side
        c.memory_writes.clear()
        return c,q
    def check_live(c,side):
        assert all(c.regs[k]==v for k,v in live.items()) and c.regs[13]==side
    def guard(c,side,accepted):
        stop=sym['suffix_add_commit' if accepted else 'suffix_add_reject']
        assert c.execute(sym['suffix_add_install'],stop=stop,max_steps=5000)=='return'
        assert not c.memory_writes
        check_live(c,side)
    accepts=rejects=0
    for side in (0,4):
        for count in (3,5,9,32):
            c,q=fixture(side,count)
            guard(c,side,True)
            assert c.execute(sym['suffix_add_commit'],stop=sym['update_menu'],max_steps=5000)=='return'
            a=q&0x1fffffff
            expected=[]
            for i in range(count-1):
                expected.extend([(a+i*64+57,1,0),(a+i*64+61,1,1)])
            expected.extend([(a+(count-1)*64+57,1,0x17),(a+(count-1)*64+58,1,0)])
            assert c.memory_writes[:len(expected)]==expected
            actual=c.memory_writes[len(expected):]
            assert actual==[(0x04000f40,4,sym['rsp_clip_text_start']),
                            (0x04000de8,4,0x0646c0d8),(0x04000dec,4,0xf0808109),
                            (0x04000df0,4,0x08824948),(0x04000df4,4,0x83ff0000)],actual
            check_live(c,side);accepts+=1
        c,q=fixture(side,2)  # No nonempty preceding interval.
        guard(c,side,False);rejects+=1
        count=5
        mutations=[(sym[k],v^1,n) for k,(v,n) in fields.items()]
        mutations += [(sym['hcomp_cgram_event_count'],v,2) for v in (0,1,2,34,65535)]
        c,q=fixture(side,count)
        for i in range(count):
            a=q+i*64
            for off in (36,37,38,39,40,41,52,53,54,55,56,57,58,59,60,61):
                mutations.append((a+off,c.read(a+off,1)^1,1))
        mutations.extend([(q+63,1,1),(q+62,0,1),(q+64+63,0,1),
                          (q+128+63,44,1),(q+3*64+62,0x20,1),
                          (q+4*64+62,1,1),(q+4*64+63,223,1)])
        for off,v,n in mutations:
            c,q=fixture(side,count);c.write(off,v,n);c.memory_writes.clear()
            guard(c,side,False)
            # Rejected path must reach the original general clip fallback.
            c.execute(sym['suffix_add_reject'],stop=sym['clip_frame'],max_steps=20)
            assert not c.memory_writes
            check_live(c,side);rejects+=1
    print(f'SUFFIX_GUARD_LINKED PASS {accepts} accepts / {rejects} read-only rejections')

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
