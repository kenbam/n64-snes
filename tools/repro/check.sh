#!/bin/bash
# check.sh SOURCE BUILD
# Runs the author's linked tests on a finished build. BUILD is a folder with
# build/ (ELF files) and the ROM, as "make" leaves it. Needs only python3.
set -uo pipefail
cd "$1"; b=$2/build; elf=$b/sodium64.elf; rsp=$b/src; failed=0
run() { if out=$(python3 "scripts/$@" 2>&1); then echo "ok      $1"; else failed=1; echo "FAILED  $1"; echo "$out" | tail -8; fi; }
run test_profile_report.py
for t in test_cpu_relative_branches test_apu_lookup_reset test_spc_address_wrap test_apu_known_io_read \
         test_dsp_gain_owner test_dsp_brr_accuracy test_dsp_pitch_cache test_dsp1_vector_hilo \
         test_dsp1_inverse_hilo test_dsp1_projection_hilo test_io_ranges test_cpu_lda16_io test_cpu_abs_io \
         test_cpu_mul_div_io test_ntsc_cadence test_vram_dma test_hdma test_oam_dma test_rsp_wait \
         test_joy_auto_read test_dsp_koff_release test_mode7_dual test_mode7_mask test_dsp1_op02_clip test_dsp1_read_pair \
         test_vram_writeback test_vram_copy test_cpu_dp_poll test_vblank_cgram_dma test_mode7_handoff \
         test_vram_repeat_dma; do
    run $t.py "$elf"
done
run check_rsp_branch_delay_slots.py "$rsp/rsp_main.elf" "$rsp/rsp_mode7.elf" "$rsp/rsp_zrows.elf" "$rsp/rsp_hires.elf" "$rsp/rsp_black.elf" "$rsp/rsp_columns.elf" "$rsp/rsp_clip.elf" $(ls "$rsp"/rsp_math.elf "$rsp"/rsp_combine.elf 2>/dev/null)
run ../tools/lab/rsp_stops.py "$rsp"/rsp_*.elf
run ../tools/math/test_needed.py "$elf"
run ../tools/math/test_sub_screen.py "$elf"
run ../tools/math/test_lists.py "$elf"
run ../tools/math/test_changes.py "$elf"
run ../tools/save-test/test_reset.py "$elf"
run test_window_linked.py "$rsp/rsp_main.elf" "$rsp/rsp_mode7.elf"
run test_rsp_bg_start.py "$rsp/rsp_main.elf"
run ../tools/lab/black_chart.py "$elf"
run ../tools/lab/memory_room.py "$elf"
run test_suffix_add.py "$elf" "$rsp/rsp_clip.elf"
run test_mode7_scale.py "$elf" "$rsp/rsp_mode7.elf"
run test_mode7_rows.py "$elf" "$rsp/rsp_mode7.elf"
exit $failed
