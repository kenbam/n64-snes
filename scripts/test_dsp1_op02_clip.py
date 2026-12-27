#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Linked DSP-1 clipping math, signed limits and downstream state.

Behavioral reference: bsnes/bsnes dsp1emu.cpp, blob
c0ed19d40ab69210b0939769c8eb1594428b954a (GPLv3-or-later);
research credits Overload, The Dumper, Neviksti and Andreas Naive.
Only original mathematical test inputs; no game/firmware artifacts.
The oracle injects the correction at the old TODO entry in a temporary
linked-memory copy, preserving the existing downstream implementation.
"""
import sys
from pathlib import Path
from linked_cpu_regression import CPU, load_elf, sx32
from test_dsp1_projection_hilo import port
from test_dsp1_vector_hilo import call

FIELDS = ('aas_sin','aas_cos','azs_sin','azs_cos','azsc_sin','azsc_cos',
          'azs_sec1c','azs_sec1e','azs_sec2c','azs_sec2e','v_offset',
          'center_x','center_y','center_z','center_zc','center_ze',
          'global_x','global_y','global_z','normal_x','normal_y','normal_z',
          'vert_x','vert_y','vert_z','hori_x','hori_y','les','les_c','les_e')


def word(value):
    return ((value + 32768) & 65535) - 32768


def q15(x, y):
    return word((x * y) // 32768)


def correction(angle, bound, distance, cosine, coeffs):
    """Signed DSP-word transitions and the two independent fixed polynomials."""
    c4, c2, c1, c3 = coeffs
    error = word(max(angle, -32767) - bound)
    displacement = word(-1 - 4 * (error - int(error >= 0)))
    linear = word(c1 + q15(q15(displacement, c3), displacement))
    vof = word(-q15(q15(linear, displacement), distance))
    squared = q15(displacement, displacement)
    curvature = word(c2 + q15(squared, c4))
    corrected = word(cosine + q15(q15(squared, curvature), cosine))
    return vof, corrected


def raster(cpu, symbols, vs):
    call(cpu, symbols['write_dsp1dr'], 0x0a)
    call(cpu, symbols['write_dsp1dr'], vs & 255)
    call(cpu, symbols['write_dsp1dr'], (vs >> 8) & 255)
    # Continuous raster command returns the next line after four words.
    return [call(cpu, symbols['read_dsp1dr']) |
            (call(cpu, symbols['read_dsp1dr']) << 8) for _ in range(8)]


def run(elf):
    memory, s = load_elf(elf)
    original = CPU(memory.copy())
    coeffs = tuple(word(original.read(s['data_rom'] + 2*i, 2))
                   for i in (0x324, 0x325, 0x327, 0x328))
    assert coeffs == (2598, 10106, 25736, 5292)
    bounds = [original.read(s['azsc_bounds'] + 2*i, 2) for i in range(16)]
    # Restore the old TODO's direct jump only inside this oracle's memory.
    # Its before_instruction hook supplies the independently evaluated math.
    jump = 0x08000000 | ((s['clip_return'] & 0x0fffffff) >> 2)
    original.write(s['clip_correct'], jump, 4)
    old = original.memory.copy()
    assert old != memory
    corrected = unchanged = effective = downstream = 0
    for e, maximum in enumerate(bounds):
        height = 1 << (14-e) if e < 15 else 0
        cases = (maximum-1, maximum, maximum+1, -maximum+2,
                 -maximum+1, -maximum, -maximum-1, 32767, -32768)
        for i, angle in enumerate(cases):
            reference, actual = CPU(old.copy()), CPU(memory.copy())
            oracle_hits, actual_hits = [], []
            # Existing setup has unrelated multiply scheduling; only direct
            # new-helper proof below enforces spacing, not old routine paths.
            def inject(cpu):
                original_angle, bound, cosine = map(word,
                    (cpu.regs[8], cpu.regs[24], cpu.regs[14]))
                distance = word(cpu.read(s['les'], 2))
                v, c = correction(original_angle, bound, distance, cosine, coeffs)
                cpu.regs[13], cpu.regs[14] = sx32(v), sx32(c)
                cpu.write(s['azsc_cos'], c & 65535, 2)
                oracle_hits.append((v, c, cosine))
            reference.before_instruction[s['clip_correct']] = inject
            actual.before_instruction[s['clip_correct']] = lambda _: actual_hits.append(True)
            distance = (0, 1, 256, 32767, -32768)[(e+i) % 5]
            azimuth = (0, 0x1234, -0x4000, 0x7fff)[(e+i) % 4]
            camera = (123, -456, height, 0, distance, azimuth, angle)
            command = (0x02, 0x12, 0x22, 0x32)[(e+i) % 4]
            expected = port(reference, s, command, camera, 4)
            result = port(actual, s, command, camera, 4)
            assert expected == result, (e, camera, command, expected, result)
            assert word(actual.read(s['center_ze'], 2)) == -e
            clipped = angle >= maximum or angle <= -maximum
            assert bool(oracle_hits) == bool(actual_hits) == clipped, (e, angle)
            for field in FIELDS:
                assert reference.read(s[field], 2) == actual.read(s[field], 2), (e, angle, field)
            if clipped:
                corrected += 1
                v, c, original_cos = oracle_hits[0]
                effective += bool(v or c != original_cos)
            else:
                unchanged += 1
            if i in (0, 1, 5, 7, 8):
                assert port(reference, s, 6, (123,456,789), 3) == port(actual, s, 6, (123,456,789), 3)
                assert port(reference, s, 0x0e, (-128,64), 2) == port(actual, s, 0x0e, (-128,64), 2)
                assert raster(reference, s, -27) == raster(actual, s, -27)
                downstream += 3
    assert corrected == 96 and unchanged == 48 and effective > 40
    assert downstream == 240
    # Exercise the actual appended helper with signed-word extremes, including
    # displacement wrap around the +/-8192 transition and cosine overflow.
    direct = CPU(memory.copy())
    direct.enforce_hilo_spacing = True
    helper_cases = 0
    maxaz = bounds[0]
    for angle, bound in ((maxaz,maxaz),(maxaz+1,maxaz),(-maxaz,-maxaz),
                         (-32768,-maxaz),(32767,maxaz),(maxaz+8192,maxaz)):
        for distance in (0, 1, 256, 32767, -32768):
            for cosine in (5771, 0, 32767, -32768):
                direct.pattern(angle & 65535)
                direct.regs[8] = sx32(angle)
                direct.regs[24] = sx32(bound)
                direct.regs[14] = sx32(cosine)
                sine = direct.regs[15]
                direct.write(s['les'], distance & 65535, 2)
                direct.memory_writes.clear()
                assert direct.execute(s['dsp1_clip_q15'], s['clip_return'], 160) == 'return'
                v, c = correction(angle, bound, distance, cosine, coeffs)
                assert (word(direct.regs[13]), word(direct.regs[14])) == (v,c)
                assert direct.read(s['azsc_cos'], 2) == c & 65535
                assert direct.regs[15] == sine
                assert direct.memory_writes == [(s['azsc_cos'] & 0x1fffffff, 2, c & 65535)]
                helper_cases += 1
    assert helper_cases == 120
    print(f'DSP1_OP02_CLIP PASS corrected={corrected} unchanged={unchanged} effective={effective} '
          f'shared_fields={len(FIELDS)} downstream={downstream} helper={helper_cases}')


if __name__ == '__main__':
    run(Path(sys.argv[1]))
