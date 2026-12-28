// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
// Turns the Cx4's program into code for the N64's CPU, one page of 256 instructions at a time, when a page is first
// entered. The interpreter in cx4.c says what each instruction does. All that lives between two instructions is in the
// registers below or in struct cx4, so any instruction may call C.
#include "../upper/jobs.h"
#include "cx4.h"
#include "memory.h"

enum { ZERO = 0, T0 = 8, T1, T2, T3, V0 = 2, A0 = 4, A1, A2, RA = 31, SP = 29,
	ACC = 16, NZ, CARRY, CHIP, RAM_BASE, POINTER, LOW24, LEFT }; // s0 to s7
// The program is in the cartridge, so translated code stays right. The two games use pages 0 to 15
#define PAGES 16
#define LONGEST 24      // Words that one instruction can become
_Static_assert(PAGES * (256 * LONGEST + 7) * 4 <= CX4_CODE_SIZE, "There is room for all pages");
#define OFFSET(field) ((uint32_t)__builtin_offsetof(struct cx4, field))

extern int cx4_enter(struct cx4 *c, uint32_t code); // hook.S. Below 0 if it took too long
extern const uint32_t cx4_leave[];

static uint32_t *const buffer = (uint32_t *)CX4_CODE;
static uint32_t used, page_base;
static uint32_t *entries[PAGES];
static uint32_t (*const entry_space)[256] = (uint32_t (*)[256])(CX4_CODE + CX4_CODE_SIZE);

static uint32_t *out;
static struct { uint32_t *at; uint32_t target; } fixes[512];
static uint32_t fix_count;
uint32_t cx4_most;              // Words that an instruction became, for lab builds

static void put(uint32_t word) { *out++ = word; }
static void r_type(uint32_t f, uint32_t d, uint32_t s, uint32_t t) { put(s << 21 | t << 16 | d << 11 | f); }
static void shift(uint32_t f, uint32_t d, uint32_t t, uint32_t by) { put(t << 16 | d << 11 | by << 6 | f); }
static void i_type(uint32_t op, uint32_t t, uint32_t s, uint32_t v) { put(op << 26 | s << 21 | t << 16 | (v & 0xFFFF)); }
#define SLL 0x00
#define SRL 0x02
#define SRA 0x03
#define SLLV 0x04
#define SRLV 0x06
#define SRAV 0x07
#define ADDU 0x21
#define SUBU 0x23
#define AND 0x24
#define OR 0x25
#define XOR 0x26
#define SLTU 0x2B
#define BEQ 0x04
#define BNE 0x05
#define ADDIU 0x09
#define SLTIU 0x0B
#define ANDI 0x0C
#define ORI 0x0D
#define XORI 0x0E
#define LUI 0x0F
#define LW 0x23
#define LBU 0x24
#define SB 0x28
#define SW 0x2B
static void move(uint32_t d, uint32_t s) { r_type(OR, d, s, ZERO); }
static void nop(void) { put(0); }
static void constant(uint32_t d, uint32_t v)
{
	if (v >> 16) {
		i_type(LUI, d, ZERO, v >> 16);
		if (v & 0xFFFF) i_type(ORI, d, d, v);
	} else i_type(ORI, d, ZERO, v);
}
static void jump(uint32_t op, uint32_t address) { put(op << 26 | (address >> 2 & 0x3FFFFFF)); }
static void call_c(uint32_t function) { jump(3, function); move(A0, CHIP); }

// A branch or jump to another instruction of this page. Its place may not be known yet
static void to_entry(uint32_t word, uint32_t target)
{
	fixes[fix_count].at = out;
	fixes[fix_count++].target = target;
	put(word);
	nop();
}

static uint32_t operand(uint32_t low, uint32_t spare)
{
	if (low == A) return ACC;
	if (low == RAM_ADDRESS) return POINTER;
	if (low == 0x50) return ZERO;
	if (low == 0x51) return LOW24;
	if (low >= 0x50 && low < R0) constant(spare, cx4_constants[low - 0x50]);
	else i_type(LW, spare, CHIP, low * 4);
	return spare;
}

static void store(uint32_t low, uint32_t s)
{
	if (low == A) move(ACC, s);
	else if (low == RAM_ADDRESS) move(POINTER, s);
	else if (low < 0x50 || low >= R0) i_type(SW, s, CHIP, low * 4);
}

static uint32_t shifted(uint32_t op)
{
	static const uint8_t by[4] = { 0, 1, 8, 16 };
	uint32_t n = by[op >> 8 & 3];
	if (!n) return ACC;
	shift(SLL, T0, ACC, n);
	r_type(AND, T0, T0, LOW24);
	return T0;
}

// What an instruction does with the flags
#define BIT(k) (1ull << (k))
#define READS_NZ (BIT(0x03) | BIT(0x05) | BIT(0x0B) | BIT(0x0D))
#define READS_CARRY (BIT(0x04) | BIT(0x0C))
#define SETS_CARRY (BIT(0x12) | BIT(0x13) | BIT(0x14) | BIT(0x15) | 0x3Full << 0x20)
#define SETS_NZ (SETS_CARRY | BIT(0x16) | 0x3FFFull << 0x2A)
#define LEAVES (BIT(0x02) | BIT(0x0A) | BIT(0x0F) | BIT(0x3F) | BIT(0x09))

static uint32_t opcode(const uint8_t *code, uint32_t pc) { return code[pc * 2] | code[pc * 2 + 1] << 8; }

static int needed(const uint8_t *code, uint32_t pc, uint64_t reads, uint64_t sets)
{
	while (++pc < 256) {
		uint64_t k = BIT(opcode(code, pc) >> 10);
		if (k & sets) return 0;
		if (k & (reads | LEAVES | READS_NZ | READS_CARRY)) return 1; // Another way may need them
	}
	return 1;
}

static void translate(uint32_t bank);

// The page register has changed, or a program begins
static uint32_t enter(struct cx4 *c, uint32_t pc)
{
	uint32_t bank = c->page;
	if (bank >= PAGES) {
		if (!c->unknown) c->unknown = 0x20000 | bank;
		return (uint32_t)cx4_leave;
	}
	if (!entries[bank]) translate(bank);
	return entries[bank][pc];
}

static struct cx4 *chip;
static uint32_t read_bus(struct cx4 *c) { return cx4_bus_read(c, c->r[BUS_ADDRESS]); }

// In every way that can lead back. A program that never ends would hang the console
static void count(void)
{
	i_type(ADDIU, LEFT, LEFT, -1);
	i_type(0x01, 1, LEFT, 3); // bgez: over the way out
	nop();
	jump(2, (uint32_t)cx4_leave);
	nop();
}

static void go(uint32_t op, uint32_t pc)
{
	uint32_t low = op & 0xFF;
	if (op & 0x200 || low <= pc) count();
	if (op & 0x200) {
		i_type(ORI, A1, ZERO, low);
		call_c((uint32_t)enter);
		r_type(0x08, 0, V0, 0); // jr
		nop();
		return;
	}
	to_entry(2u << 26, low);
}

static void one(const uint8_t *code, uint32_t pc)
{
	uint32_t op = opcode(code, pc), low = op & 0xFF, k = op >> 10, x, y, *skip = 0;
	int nz = needed(code, pc, READS_NZ, SETS_NZ), carry = needed(code, pc, READS_CARRY, SETS_CARRY);
	switch (k) {
	case 0x00: case 0x07: return;

	case 0x02: case 0x03: case 0x04: case 0x05: case 0x0A: case 0x0B: case 0x0C: case 0x0D:
		// Branch over all of it if the condition is not met
		if ((k & 7) != 2) {
			if ((k & 7) == 5) shift(SLL, T0, NZ, 8);
			skip = out;
			put(0);
			nop();
		}
		if (k & 8) {
			// The return address goes to the chip's stack. Its place is patched below
			uint32_t *place = out;
			put(0); put(0);
			i_type(LW, T0, CHIP, OFFSET(depth));
			i_type(ANDI, T2, T0, 15);
			shift(SLL, T2, T2, 2);
			r_type(ADDU, T2, T2, CHIP);
			i_type(SW, T1, T2, OFFSET(stack));
			i_type(ADDIU, T0, T0, 1);
			i_type(SW, T0, CHIP, OFFSET(depth));
			go(op, pc);
			x = (uint32_t)out;
			place[0] = LUI << 26 | T1 << 16 | x >> 16;
			place[1] = ORI << 26 | T1 << 21 | T1 << 16 | (x & 0xFFFF);
		} else {
			go(op, pc);
		}
		if (skip) {
			uint32_t by = (uint32_t)(out - skip - 1) & 0xFFFF;
			if ((k & 7) == 3) *skip = BNE << 26 | NZ << 21 | by;
			else if ((k & 7) == 4) *skip = BEQ << 26 | CARRY << 21 | by;
			else *skip = 1u << 26 | T0 << 21 | 1 << 16 | by; // bgez
		}
		return;

	case 0x09:
		x = op >> 8 & 3;
		y = (pc + 2) & 0xFF;
		if (y < pc) count();
		if (x == 1) to_entry((low & 1 ? BNE : BEQ) << 26 | CARRY << 21, y);
		else if (x == 2) to_entry((low & 1 ? BEQ : BNE) << 26 | NZ << 21, y);
		else if (x == 3) {
			shift(SLL, T0, NZ, 8);
			to_entry(1u << 26 | T0 << 21 | (low & 1 ? 0 : 1) << 16, y); // bltz, bgez
		} else if (!(low & 1)) to_entry(BEQ << 26, y);
		return;

	case 0x0F:
		count();
		i_type(LW, T0, CHIP, OFFSET(depth));
		i_type(ADDIU, T0, T0, -1);
		i_type(SW, T0, CHIP, OFFSET(depth));
		i_type(ANDI, T0, T0, 15);
		shift(SLL, T0, T0, 2);
		r_type(ADDU, T0, T0, CHIP);
		i_type(LW, T1, T0, OFFSET(stack));
		r_type(0x08, 0, T1, 0);
		nop();
		return;

	case 0x10:
		i_type(LW, T0, CHIP, BUS_ADDRESS * 4);
		i_type(ADDIU, T0, T0, 1);
		r_type(AND, T0, T0, LOW24);
		i_type(SW, T0, CHIP, BUS_ADDRESS * 4);
		return;

	case 0x12: case 0x13: case 0x14: case 0x15: case 0x22: case 0x23: case 0x24: case 0x25:
		y = shifted(op);
		x = k & 1 ? T1 : operand(low, T1);
		if (k & 1) i_type(ORI, T1, ZERO, low);
		if ((k & 7) >= 4) { uint32_t swap = x; x = y; y = swap; }
		if (carry) {
			r_type(SLTU, T2, x, y);
			i_type(XORI, CARRY, T2, 1);
		}
		if (k >= 0x20 || nz) {
			r_type(SUBU, T2, x, y);
			r_type(AND, k >= 0x20 ? ACC : NZ, T2, LOW24);
			if (k >= 0x20 && nz) move(NZ, ACC);
		}
		return;

	case 0x16:
		x = op >> 8 & 3;
		if (x != 1 && x != 2) break;
		x = x == 1 ? 24 : 16;
		shift(SLL, T0, ACC, x);
		shift(SRA, T0, T0, x);
		r_type(AND, ACC, T0, LOW24);
		goto result;

	case 0x18: case 0x19:
		if (k == 0x19) { i_type(ORI, T1, ZERO, low); x = T1; }
		else if (low == BUS_READ) { call_c((uint32_t)read_bus); x = V0; }
		else x = operand(low, T1);
		switch (op >> 8 & 3) {
		case 0: move(ACC, x); break;
		case 1: i_type(SW, x, CHIP, BUS_DATA * 4); break;
		case 2: i_type(SW, x, CHIP, BUS_ADDRESS * 4); break;
		case 3: i_type(ANDI, T0, x, 0x7FFF); i_type(SW, T0, CHIP, OFFSET(page)); break;
		}
		return;

	case 0x1A: case 0x1B: case 0x3A: case 0x3B:
		if ((op >> 8 & 3) == 3) break;
		if (k & 1) {
			i_type(ADDIU, T0, POINTER, low);
			i_type(ANDI, T0, T0, 0xFFF);
		} else i_type(ANDI, T0, operand(low, T0), 0xFFF);
		r_type(ADDU, T0, T0, RAM_BASE);
		x = 3 - (op >> 8 & 3); // The byte's place in the word
		if (k < 0x20) {
			// The rest of the chip's 4 KB always reads 0, because cx4_store leaves it out
			i_type(LBU, T1, T0, 0);
			i_type(SB, T1, CHIP, RAM_DATA * 4 + x);
		} else {
			i_type(LBU, T1, CHIP, RAM_DATA * 4 + x);
			r_type(SUBU, T2, T0, RAM_BASE);
			i_type(SLTIU, T2, T2, 0xC00);
			i_type(BEQ, ZERO, T2, 2);
			nop();
			i_type(SB, T1, T0, 0);
		}
		return;

	case 0x1C:
		i_type(ANDI, T0, operand(low, T0), 0x3FF);
		shift(SLL, T0, T0, 2);
		x = (uint32_t)cx4_table;
		i_type(LUI, T1, ZERO, (x + 0x8000) >> 16);
		r_type(ADDU, T1, T1, T0);
		i_type(LW, T1, T1, x);
		i_type(SW, T1, CHIP, TABLE_DATA * 4);
		return;
	case 0x1D:
		constant(T1, cx4_table[op & 0x3FF]);
		i_type(SW, T1, CHIP, TABLE_DATA * 4);
		return;

	case 0x1E: case 0x1F:
		if (k & 1) { i_type(ORI, T1, ZERO, op & 0x100 ? low & 0x7F : low); x = T1; }
		else { x = operand(low, T1); i_type(ANDI, T1, x, op & 0x100 ? 0x7F : 0xFF); x = T1; }
		i_type(SB, x, CHIP, OFFSET(page) + (op & 0x100 ? 2 : 3));
		return;

	case 0x20: case 0x21:
		y = shifted(op);
		if (k & 1) i_type(ADDIU, T0, y, low);
		else r_type(ADDU, T0, y, operand(low, T1));
		if (carry) shift(SRL, CARRY, T0, 24);
		r_type(AND, ACC, T0, LOW24);
		goto result;

	case 0x26: case 0x27:
		if (k & 1) { i_type(ORI, T1, ZERO, low); x = T1; } else x = operand(low, T1);
		shift(SLL, T0, ACC, 8);
		shift(SLL, T1, x, 8);
		r_type(0x18, 0, T0, T1);        // mult: the product times 65536
		r_type(0x10, T2, 0, 0);         // mfhi
		r_type(0x12, T3, 0, 0);         // mflo
		shift(SRL, T0, T2, 8);
		i_type(SW, T0, CHIP, MUL_HIGH * 4);
		shift(SLL, T2, T2, 16);
		shift(SRL, T3, T3, 16);
		r_type(OR, T3, T3, T2);
		r_type(AND, T3, T3, LOW24);
		i_type(SW, T3, CHIP, MUL_LOW * 4);
		return;

	case 0x2A: case 0x2B: case 0x2C: case 0x2D: case 0x2E: case 0x2F:
		y = shifted(op);
		if (k & 1) i_type(k == 0x2B ? XORI : k == 0x2D ? ANDI : ORI, ACC, y, low);
		else r_type(k == 0x2A ? XOR : k == 0x2C ? AND : OR, ACC, y, operand(low, T1));
		goto result;

	case 0x30: case 0x32: case 0x36: {
		uint32_t s = k == 0x32 ? T0 : ACC;
		x = operand(low, T1);
		if (k == 0x32) { shift(SLL, T0, ACC, 8); shift(SRA, T0, T0, 8); }
		r_type(k == 0x30 ? SRLV : k == 0x32 ? SRAV : SLLV, ACC, x, s); // The CPU takes 5 bits too
		if (k != 0x30) r_type(AND, ACC, ACC, LOW24);
		goto result;
	}
	case 0x31: shift(SRL, ACC, ACC, low & 0x1F); goto result;
	case 0x33:
		shift(SLL, T0, ACC, 8);
		shift(SRA, T0, T0, 8);
		shift(SRA, T0, T0, low & 0x1F);
		r_type(AND, ACC, T0, LOW24);
		goto result;
	case 0x37:
		shift(SLL, T0, ACC, low & 0x1F);
		r_type(AND, ACC, T0, LOW24);
		goto result;
	case 0x34:
		i_type(ANDI, T1, operand(low, T1), 0x1F);
		i_type(SLTIU, T2, T1, 24);
		i_type(BNE, ZERO, T2, 2);
		nop();
		i_type(ADDIU, T1, T1, -24);
		i_type(ORI, T2, ZERO, 24);
		r_type(SUBU, T2, T2, T1);
		r_type(SRLV, T0, T1, ACC);
		r_type(SLLV, T2, T2, ACC);
		r_type(OR, T0, T0, T2);
		r_type(AND, ACC, T0, LOW24);
		goto result;
	case 0x35:
		x = (low & 0x1F) % 24;
		shift(SRL, T0, ACC, x);
		shift(SLL, T1, ACC, 24 - x);
		r_type(OR, T0, T0, T1);
		r_type(AND, ACC, T0, LOW24);
	result:
		if (nz) move(NZ, ACC);
		return;

	case 0x38: store(low, ACC); return;
	case 0x3C:
		x = operand(low, T1);
		move(T0, ACC);
		move(ACC, x);
		store(low, T0);
		return;
	case 0x3F: jump(2, (uint32_t)cx4_leave); nop(); return;
	}
	constant(T1, op | 0x10000);
	i_type(SW, T1, CHIP, OFFSET(unknown));
	jump(2, (uint32_t)cx4_leave);
	nop();
}

static void translate(uint32_t bank)
{
	const uint8_t *code = cx4_code(chip, page_base + bank * 512);
	uint32_t *start = out = buffer + used, *e = entry_space[bank];
	fix_count = 0;
	for (uint32_t pc = 0; pc < 256; pc++) {
		e[pc] = (uint32_t)out;
		one(code, pc);
		if (out - (uint32_t *)e[pc] > (int32_t)cx4_most) cx4_most = out - (uint32_t *)e[pc];
	}
	count();
	to_entry(2u << 26, 0);
	for (uint32_t i = 0; i < fix_count; i++) {
		uint32_t *at = fixes[i].at, to = e[fixes[i].target];
		if (*at >> 26 == 2) *at |= to >> 2 & 0x3FFFFFF;
		else *at |= (uint32_t)((uint32_t *)to - at - 1) & 0xFFFF;
	}
	used = out - buffer;
	for (uint32_t a = (uint32_t)start & ~15u; a < (uint32_t)out; a += 16)
		__asm__ volatile("cache 0x19, 0(%0); cache 0x10, 0(%0)" : : "r"(a));
	entries[bank] = e;
}

int cx4_run_fast(struct cx4 *c, uint32_t base, uint32_t bank, uint32_t pc)
{
	if (base != page_base || c != chip) {
		page_base = base;
		chip = c;
		used = 0;
		for (int i = 0; i < PAGES; i++) entries[i] = 0;
		for (int i = 0; i < 16; i++) c->stack[i] = (uint32_t)cx4_leave; // For a return without a call
	}
	if (bank >= PAGES) {
		chip = 0; // The interpreter keeps other values on the stack, so begin again after it
		return cx4_run(c, base, bank, pc);
	}
	uint32_t page = c->page;
	c->page = bank;
	uint32_t code = enter(c, pc);
	c->page = page;
	if (cx4_enter(c, code) >= 0) return 1;
	c->unknown = 0x30000; // It went around its loops for too long
	return 0;
}

#ifdef CX4_COMPARE
// Runs the interpreter too, and counts the runs that end in another way
extern uint32_t cx4_wrong, cx4_first;
int cx4_run_both(struct cx4 *c, uint32_t base, uint32_t bank, uint32_t pc)
{
	static struct cx4 other;
	static uint8_t ram[0xC00];
	uint32_t *a = (uint32_t *)c, *b = (uint32_t *)&other, i, wrong = 0;
	for (i = 0; i < sizeof other / 4; i++) b[i] = a[i];
	for (i = 0; i < sizeof ram / 4; i++) ((uint32_t *)ram)[i] = ((uint32_t *)c->ram)[i];
	other.ram = ram;
	cx4_run(&other, base, bank, pc);
	cx4_run_fast(c, base, bank, pc);
	other.bank = c->bank;
	for (i = 0; i < OFFSET(stack) / 4 && !wrong; i++) if (a[i] != b[i]) wrong = 0x10000 | i;
	for (i = 0; i < sizeof ram / 4 && !wrong; i++) if (((uint32_t *)ram)[i] != ((uint32_t *)c->ram)[i]) wrong = 0x20000 | i;
	if (wrong && !cx4_wrong++) cx4_first = bank << 24 | pc << 16 | (wrong >> 4 & 0xF000) | (wrong & 0xFFF);
	return !wrong;
}
#endif
