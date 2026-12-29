"""The cycle probe must distinguish emitted code from reused JIT storage."""

from argparse import Namespace
import unittest

from apu_cycle_proof import executable_block, find_cycle_debit


START = 0x801C0020
SYMBOLS = Namespace(cpu_execute=0x80005000, jit_exit_nz=0x80006AE0, apu_poll_return=0x8000DBE0)


def words(*values):
    return b"".join(value.to_bytes(4, "big") for value in values)


def jump(target):
    return 0x08000000 | ((target >> 2) & 0x03FFFFFF)


class BlockDebitTests(unittest.TestCase):
    def test_reused_mul_bra_allocation(self):
        # The exit charges -273 at offset 52. A previous -42 survives at 80.
        block = bytes(48) + words(jump(SYMBOLS.jit_exit_nz), 0x2273FEEF)
        allocation = block + bytes(24) + words(0x2273FFD6) + bytes(8)
        code = executable_block(allocation, START, SYMBOLS)
        self.assertEqual(code, block)
        debit, matches = find_cycle_debit(code)
        self.assertEqual(debit, -273)
        self.assertEqual([m["offset"] for m in matches], [52])

    def test_conditional_debit_and_call_are_inside_the_block(self):
        block = words(0x0C000140, 0, 0x2273FFD6, jump(SYMBOLS.jit_exit_nz), 0x2273FFAC)
        code = executable_block(block + words(0x22730001) * 8, START, SYMBOLS)
        debit, matches = find_cycle_debit(code)
        self.assertEqual(debit, -84)
        self.assertEqual([m["debit"] for m in matches], [-42, -84])

    def test_unreserved_exits(self):
        for target in (SYMBOLS.cpu_execute, SYMBOLS.apu_poll_return):
            block = words(jump(target), 0x2273FFAC)
            self.assertEqual(executable_block(block, START, SYMBOLS), block)

    def test_compact_calls_and_direct_z_reserve_exact_space(self):
        helper = 0x80002640
        linked = Namespace(**vars(SYMBOLS), compact_calls={helper: 8})
        call = jump(helper) | 0x04000000
        for target, branch, exit_bytes in (
            (linked.cpu_execute, (), 0),
            (linked.jit_exit_nz, (), 36),
            (linked.jit_exit_nz, (0x10060003, 0, 0x2273FFD6, 0), 40),
            (linked.jit_exit_nz, (0x14060003, 0, 0x2273FFD6, 0), 40),
        ):
            block = words(call, 0, call, 0, *branch, jump(target), 0x2273FFAC)
            allocation = block + words(call, 0x2273FFD6) + bytes(8 + exit_bytes)
            self.assertEqual(executable_block(allocation, START, linked), block)
            for bad in (allocation[:-4], allocation + bytes(4), bytes(4) + allocation[4:]):
                with self.assertRaises(ValueError):
                    executable_block(bad, START, linked)

    def test_malformed_blocks_are_rejected(self):
        normal = jump(SYMBOLS.cpu_execute)
        shared = jump(SYMBOLS.jit_exit_nz)
        debit = 0x2273FFAC
        for block in (
            words(debit), words(normal), words(normal, 0, debit),
            words(normal, debit, debit), words(jump(0x80004320), debit),
            words(shared, debit) + bytes(28), words(shared, debit) + bytes(40),
            words(normal, debit) + b"\0",
        ):
            with self.subTest(block=block.hex()), self.assertRaises(ValueError):
                executable_block(block, START, SYMBOLS)
