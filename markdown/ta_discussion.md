# HW3 助教討論整理

來源：NTU COOL「[HW3] Discussion」，EEE5022，115-1（2026 Fall）。

保留原始問答的內容、技術條件與回覆日期；移除網頁導覽、重複姓名、按鈕、招呼與簽名。英文有輕度拼字與語句修整，並非逐字轉錄；額外說明標為「整理註」。原討論的 Q15、Q16、Q42 編號重複，以下以 A／B 區分；重複張貼的 Q27 合併為一則。此文件是討論紀錄，不表示目前 RTL 已符合所有要求。

## 主題索引

| 主題 | 問答 |
| --- | --- |
| 條碼方向、尺寸、完整性與背景干擾 | [Q1](#q1-barcode-orientation)、[Q2](#q2-barcode-size-and-background-patterns)、[Q11](#q11-invalid-configurations-and-barcode-integrity)、[Q23](#q23-barcode-boundaries)、[Q24](#q24-lsb-and-full-pattern-verification)、[Q38](#q38-number-of-valid-barcodes) |
| 權重、像素與 SRAM | [Q9](#q9-weight-loading-order)、[Q14](#q14-w4-low-bits)、[Q37](#q37-sram-selection-and-output-storage)、[Q39](#q39-pixel-number-format) |
| 握手、finish 與效能計時 | [Q5](#q5-execution-time-and-image-loading-rate)、[Q6](#q6-work-during-image-loading)、[Q7](#q7-finish-with-final-outputs)、[Q15B](#q15b-input-data-before-handshake)、[Q25](#q25-exact-clock-period-for-performance) |
| Reset 與內部暫存器 | [Q13](#q13-timing-violations-during-reset)、[Q16B](#q16b-internal-asynchronous-set)、[Q17](#q17-reset-synchronizer)、[Q20](#q20-recoveryremoval-timing-checks)、[Q21](#q21-hidden-pattern-reset-waveform)、[Q22](#q22-internal-registers-without-reset)、[Q28](#q28-report-period-with-reset-only-violations)、[Q31](#q31-reset-only-timing-violations) |
| 合成選項、限制與元件 | [Q3](#q3-synthesis-options)、[Q10](#q10-designware)、[Q15A](#q15a-synthesis-options-vs-design-constraints)、[Q27](#q27-design-rule-violations-and-grading)、[Q30](#q30-synthesis-shell)、[Q32](#q32-area-optimization)、[Q33](#q33-stricter-clock-uncertainty)、[Q35](#q35-critical-range)、[Q36](#q36-restricting-library-cells)、[Q40](#q40-leakage-power-violation)、[Q41](#q41-clock-gating-network-optimization)、[Q42A](#q42a-ideal-vs-propagated-clock-analysis)、[Q42B](#q42b-standard-cell-instantiation-and-optimization-control)、[Q44](#q44-multicycle-and-false-paths) |
| Clock period 與面積填報 | [Q8](#q8-synthesis-period-report-period-and-area)、[Q29](#q29-clock-period-precision)、[Q34](#q34-report-period-shorter-than-synthesis-period) |
| 繳交與打包 | [Q12](#q12-ntu-cool-submission-format)、[Q16A](#q16a-local-vs-adfp-submission)、[Q18](#q18-omitting-generated-files-on-ntu-cool)、[Q19](#q19-adfp-tar-location)、[Q26](#q26-netlist-and-report-folders)、[Q43](#q43-recording-the-synthesis-shell) |
| SpyGlass | [Q4](#q4-spyglass-grading)、[Q45](#q45-mixed-reset-spyglass-warning) |

## 公告與提問規則

請以 `Question 1`、`Question 2` 等格式分項提問。**不得在討論區貼上程式碼文字或程式碼截圖**，違反會扣作業總分 10 分。

助教公告：

1. Decompress `1151_hw3_vk.tar` with the following command: `tar -xvf 1151_hw3_vk.tar`.
2. For design constraints, you can only modify the clock period in the `.sdc` file. See the later answers below for specifically allowed synthesis directives and timing exceptions.
3. Because the SRAM behavioral model uses `` `celldefine `` to mark it as a cell module, add `-debug_region+cell` to the VCS command during RTL simulation to dump waveforms inside the cell.
4. NTU COOL submission does not need synthesis-generated files such as `core_syn.v`, `core_syn.sdf`, `core_syn.ddc`, or synthesis reports.
5. Save the **complete** `cvsd_hw3_vk.tar` in your home directory on the ADFP server, as in previous assignments.

## 問答紀錄

### Q1. Barcode Orientation

**Question**

Are the embedded Code 128-C barcodes always horizontal and left-to-right, or can they be rotated by 90°, 180°, or 270°?

**TA Answer — 2026-10-21（編輯於 16:48）**

Yes, the embedded Code 128-C barcodes are always horizontal and oriented from left to right. No rotation is applied.

### Q2. Barcode Size and Background Patterns

**Question**

Is the barcode always exactly 46 x 10 pixels (1 pixel per module; Start C, 2 data symbols, Stop; no quiet zone and no check digit), with all 10 rows identical?

Is it guaranteed that the random LSBs outside the barcode never form another Start C ... Stop sequence, for example, on a single row above the real barcode?

In the public patterns, we see 0-2 extra Start C patterns per image in the background, but never a full Start C ... Stop match outside the barcode.

**TA Answer — 2026-10-21**

Yes, the barcode always exactly 46 x 10 pixels with all 10 rows identical!

However, it is possible for additional Start C or Stop patterns to appear elsewhere in the image, including rows near the actual barcode.

Your design should be able to handle this situation. Remember that a valid barcode requires 10 consecutive identical rows at the same horizontal position.

### Q3. Synthesis Options

**Question**

Can we modify the `syn.tcl` to use `compile_ultra`, `set_max_area`, or `ungroup`, or must `syn.tcl` stay exactly as provided?

**TA Answer — 2026-10-21**

Yes, you are welcome to modify the synthesis options in `syn.tcl`, such as `compile_ultra`, `set_max_area`, and `ungroup` for better performance.

Just make sure your design still satisfies all synthesis timing and gate-level simulation requirements.

### Q4. SpyGlass Grading

**Question**

Is SpyGlass lint part of the HW3 grading? Are there waivable warnings/errors like in previous homeworks?

**TA Answer — 2026-10-21**

SpyGlass linting is just for your reference in this homework since you need to actually synthesize your design. It will not be part of HW3 grading.

### Q5. Execution Time and Image Loading Rate

**Question**

Is "Time" equal to the "Execution cycles" printed by the testbench (counted from the end of image loading until `o_exe_finish` is seen) multiplied by the clock period in `report.txt`?

If so, cycles where `o_in_ready` is low during image loading are not counted. Is it allowed to accept image words at a lower rate, e.g., one word every 4 cycles so that the 4 pixels are written to the SRAM one per cycle?

**TA Answer — 2026-10-21（Q5／Q6 合併回覆）**

Yes, Time = Execution cycles × Clock period specified in `report.txt`.

The execution cycles are counted from the completion of image loading until `o_exe_finish` is asserted.

Also, the methods you mentioned in Question 5&6 are allowed, as long as your design satisfies all the specifications.

### Q6. Work During Image Loading

**Question**

Following Question 5: would it be considered an improper method to keep `o_in_ready` low before accepting the last image word in order to do extra work (for example, scanning the stored image) during the uncounted loading phase?

**TA Answer — 2026-10-21**

See the combined answer in [Q5](#q5-execution-time-and-image-loading-rate): this method is allowed as long as the design satisfies all specifications.

### Q7. Finish With Final Outputs

**Question**

May `o_exe_finish` rise in the same cycle as the last group of valid outputs? The testbench still captures that group, but the spec says `o_exe_finish` should be raised after all results are output.

**TA Answer — 2026-10-21**

Yes, you can raise `o_exe_finish` to high in the same cycle as the last group of valid outputs, or in a later cycle.

### Q8. Synthesis Period, Report Period and Area

**Question**

Must the clock period in `report.txt` be the same as the one in `core_dc.sdc`? For example, could we synthesize with 4.0 ns but report 4.2 ns, as long as all gate-level simulations pass without timing violations at 4.2 ns?

Also, is the "Area" in `report.txt` the "Total cell area" in `core_syn.area` (including the SRAM macros), as in the example on slide p.39?

**TA Answer — 2026-10-21**

Yes, you may synthesize your design with 4.0 ns but report 4.2 ns, as long as all gate-level simulations pass without timing violations at 4.2 ns.

However, your synthesis timing report must also show non-negative setup slack under the synthesis constraint of 4.0 ns.

Otherwise, you will receive no credit for gate-level simulation, even if it passes at 4.2 ns.

For Area, you are correct! Just copy the "Total cell area" in `core_syn.area`; it already includes the area of SRAM macros.

### Q9. Weight Loading Order

**Question**

In Fig. 8, the 3x3 kernel is labeled with one row per cycle ("1st / 2nd / 3rd Cycle"), but the testbench packs four weights per word in order (w1-w4, w5-w8, then w9 followed by three zero bytes). Should we follow the description in the figure or the testbench?

**TA Answer — 2026-10-21**

For weight loading, please follow the testbench.

In Fig. 8, weights with the same color are loaded in the same cycle, so the figure and testbench actually illustrate the same loading order.

### Q10. DesignWare

**Question**

Can we use DesignWare components (e.g., `DW02_mult`) in the RTL?

**TA Answer — 2026-10-21**

Yes. DesignWare is allowed in this homework.

### Q11. Invalid Configurations and Barcode Integrity

**Question**

For invalid configurations in the hidden patterns, can the two data symbols be any Code 128-C value (00-99), or even an 11-module pattern that is not a Code 128 symbol at all?

Is a complete barcode (Start C + 2 data symbols + Stop) always present, i.e. the Start C and Stop symbols are never damaged or missing?

**TA Answer — 2026-10-21**

In this homework, any configuration that does not match one of the six supported modes will be considered invalid.

Also, the barcode will always be complete and undamaged, including the Start C and Stop symbols.

### Q12. NTU COOL Submission Format

**Question**

The HW3 assignment on COOL is set to "online text entry", while HW1 and HW2 accepted file uploads. Does the submission also expect the `cvsd_hw3_vk.tar` file on COOL, or only in our ADFP home directory as the spec says?

If a COOL copy is expected, could the assignment be switched to file upload? Otherwise, what should we write in the text box (for example the tar file name and version)?

**TA Answer — 2026-10-23**

The incorrect submission settings on NTU COOL have now been fixed. Please upload your homework to NTU COOL as a `cvsd_hw3_vk.tar` file.

### Q13. Timing Violations During Reset

**Question**

Do timing violations that occur during the reset period (while `i_rst_n` is low, i.e. 0.25T–2.95T in the testbench) count as violations in the gate-level simulation?

`1151_hw3_v1.pdf`, p.14 says "No timing violations or glitches in the gate-level simulation after reset", while note p.39 says the clock period in `report.txt` should "pass all gate-level simulations without any timing violations".

If there are no timing violations at all after reset is released, and only a few appear during the reset period (e.g., an SRAM CEN setup check triggered while registers go from X to 0 right after reset is asserted), is this acceptable?

**TA Answer — 2026-10-23**

Timing violations before reset is released are acceptable.

You just need to ensure that your design has no timing violations after reset is released, using the clock period in `report.txt`.

### Q14. W4 Low Bits

**Question**

In W4 mode, are the lower 4 bits of each weight byte guaranteed to be 0?

In Fig. 8 ([1151_hw3_v1.pdf](../1151_hw3_v1.pdf), p.7), the lower 4 bits of a W4 weight are drawn as dashed 0s. If a hidden pattern contains a W4 weight whose lower 4 bits are not 0, should the lower 4 bits be ignored (i.e., only the upper 4 bits are used as a 4-bit signed fixed-point number), or should the full 8 bits be used?

**TA Answer — 2026-10-23**

In W4 mode, the lower 4 bits `[3:0]` of a W4 weight are always 0s, and you can just ignore these bits.

### Q15A. Synthesis Options vs Design Constraints

**Question**

The reminder says that in the `.sdc` file we may only change the clock period. Is it allowed to add constraint commands in `syn.tcl`, for example `set_ideal_network` on an input port, as long as the synthesis timing report still shows non-negative slack and all gate-level simulations pass with no timing violations?

Or should `syn.tcl` changes be limited to compile options such as `compile_ultra`, `-retime`, and `ungroup`?

**TA Answer — 2026-10-23（編輯於 20:57）**

You are allowed to modify compile-related options in `syn.tcl`, but modifying or adding design constraints is not allowed, as it may affect the fairness of performance evaluation.

For design constraints, only the clock period in `core_dc.sdc` may be changed.

整理註：後續 [Q33](#q33-stricter-clock-uncertainty)、[Q44](#q44-multicycle-and-false-paths) 有更具體的允許條件；不要只根據此早期回覆判斷所有 timing directives。

### Q15B. Input Data Before Handshake

**Question**

When `o_in_ready` is 0 but `i_in_valid` is 1, the testbench keeps the word on `i_in_data`. Is the design allowed to read and use this data before it sets `o_in_ready` to 1 (before the handshake is completed)? This only happens for the last image word, during the loading phase.

**TA Answer — 2026-10-23（編輯於 22:00）**

Yes, you may use the input image word at that time.

### Q16A. Local vs ADFP Submission

**Question**

`Netlist/core_syn.v`, `core_syn.sdf`, `core_syn.ddc`, `Report/core_syn.area`, and `core_syn.timing` are generated on the ADFP server, and we cannot download files from the server.

Should the tar we upload to NTU COOL contain only the files we have locally (`01_RTL`, `syn.tcl`, `flist.sv`, `core_dc.sdc`, `rtl_03.f`, `report.txt`), while the complete `cvsd_hw3_vk.tar` stays in our home directory on the server?

**TA Answer — 2026-10-23（編輯於 20:57）**

Yes, the tar file you submit to NTU COOL only needs to contain the files available on your local PC, such as your RTL design files in `01_RTL/`, `syn.tcl`, `flist.sv`, `core_dc.sdc`, `rtl_03.f` and `report.txt`.

Meanwhile, the complete `cvsd_hw3_vk.tar` should be in your home directory on the ADFP server, just like previous assignments.

### Q16B. Internal Asynchronous Set

**Question**

Is it OK to add an asynchronous set to some internal registers, even though the design works the same without it?

**TA Answer — 2026-10-23（編輯於 22:00）**

Yes, asynchronous set is allowed for internal registers, as long as your design satisfies all the specifications and passes gate-level simulation.

### Q17. Reset Synchronizer

**Question**

All outputs are reset asynchronously by `i_rst_n`. Is it OK if some internal registers use a synchronous reset, using `i_rst_n` after it passes through two flip-flops (a reset synchronizer)?

**TA Answer — 2026-10-23（編輯於 22:00）**

Yes, you may use a reset synchronizer as long as your design still meets all specs. It's a good approach to avoid some timing violations caused by asynchronous reset deassertion.

### Q18. Omitting Generated Files on NTU COOL

**Question**

I have generated the complete `cvsd_hw3_vk.tar` file on ADFP. However, because files cannot be downloaded from ADFP to my local computer, I do not have local copies of the generated `core_syn.v`, `.sdf`, `.ddc`, or synthesis reports.

How should I submit the homework to NTU COOL to ensure that its contents match the ADFP submission? May these generated files and reports be omitted from the NTU COOL submission?

**TA Answer — 2026-10-23（Q18／Q19 合併回覆）**

Yes, you may omit the generated netlist, SDF, DDC, and synthesis reports from the tar file uploaded to NTU COOL.

Meanwhile, the complete `cvsd_hw3_vk.tar` should be in your home directory on the ADFP server, just like previous assignments.

### Q19. ADFP Tar Location

**Question**

The submission slide does not specify where to place `cvsd_hw3_vk.tar`. Should we place it in our ADFP account's home directory, as in the previous assignments?

**TA Answer — 2026-10-23**

See the combined answer in [Q18](#q18-omitting-generated-files-on-ntu-cool): put the complete tar file in your ADFP home directory.

### Q20. Recovery/Removal Timing Checks

**Question**

Following A15: may we add `set enable_recovery_removal_arcs true` to `syn.tcl` (before `compile_ultra`)? It adds no constraint and changes nothing in `core_dc.sdc`. It only makes DC also check the recovery/removal timing of the asynchronous reset pins against the existing clock and input-delay constraints.

By default, DC skips these checks, so the reset buffer tree it builds is never timed. We ask because the reset tree DC builds in our design is about 3.4 ns, while the testbench releases `i_rst_n` only 0.55T before the next rising edge (at 2.95T, edge at 3.5T). This causes recovery violations on the first edge after reset is released, even though the synthesis slack is MET.

**TA Answer — 2026-10-24**

Yes, you may add `set enable_recovery_removal_arcs true` to `syn.tcl` since it enables additional timing checks rather than modifying design constraints.

### Q21. Hidden Pattern Reset Waveform

**Question**

Will the gate-level simulation of the hidden patterns use the same reset waveform as the released testbench (`i_rst_n` goes low at 0.25T and is released at 2.95T, i.e. 0.55T before a rising clock edge)?

**TA Answer — 2026-10-24**

Yes, TA will use the same reset waveform for hidden patterns as the released one.

### Q22. Internal Registers Without Reset

**Question**

Spec rule 5 requires all outputs to be reset while `i_rst_n` is low. May internal registers that are always written before they are read (e.g., datapath pipeline registers) have no reset at all?

Before their first write, they would be X in gate-level simulation, so `o_out_data` could be X while `o_out_valid` is 0 (the output registers themselves are still reset by `i_rst_n`). Is that acceptable?

**TA Answer — 2026-10-24**

It's OK for internal registers to have no reset signals, as long as they are initialized before their contents affect any valid output or control decision.

### Q23. Barcode Boundaries

**Question**

Is the barcode always connected in the image and won't be split into two parts on the right and left of the image, like a newline in a horizontally read article?

**TA Answer — 2026-10-24**

Yes, the barcode is a contiguous 46 × 10 pixel rectangle entirely within the image boundaries. It will not wrap from the right edge to the left edge of the next row.

### Q24. LSB and Full Pattern Verification

**Question**

To double check, is it required to check the MSB of 10×46 pixels to get K/W?

整理註：提問者後續確認 MSB 為筆誤，應為 LSB。

**TA Answer — 2026-10-24**

The barcode is embedded in LSB (bit 0) of each pixel, not the MSB.

To accept a barcode, you must verify that 10 consecutive rows contain the same complete 46-bit barcode pattern at the same horizontal position, including Start C, the two data symbols, and Stop. K/W are decoded from the two data symbols.

A pattern missing any required component cannot be considered a valid barcode.

### Q25. Exact Clock Period for Performance

**Question**

If I set the gate-level simulation clock period to 3.5 ns (`CYCLE = 3.5`), the half-period `#(CYCLE/2.0)` is 1.75 ns. Since the testbench uses `` `timescale 1ns/1ps ``, the simulator resolves 1.75 ns exactly without rounding up to 1.8 ns.

Will the execution time for the performance metric be calculated using the exact 3.5 ns period × cycle count, rather than being rounded to 3.6 ns?

**TA Answer — 2026-10-25**

Yes, the performance metric will use the exact clock period (i.e. 3.5 ns) specified in `report.txt`, without rounding it up to 3.6 ns.

Just make sure your design passes all gate-level simulations without timing violations after reset is released at the specified clock period.

### Q26. Netlist and Report Folders

**Question**

Since the submission rule says we need to pack `Netlist/` and `Report/` in `cvsd_hw3_vk.tar`, does that mean for NTU COOL submission we do not need to have these folders in the tar, only in the ADFP server?

**Follow-up — 2026-10-24**

The student acknowledged finding the earlier answer. There is no separate TA reply to Q26; see [Q18](#q18-omitting-generated-files-on-ntu-cool).

### Q27. Design Rule Violations and Grading

**Question**

According to the HW3 specifications (pp.7–9), the setup timing slack must be non-negative (MET). The grading policy also states that violating other rules may result in a performance score penalty of 0.7×.

If the synthesis setup timing slack is non-negative and gate-level simulation passes, but `report_constraint -all_violators` still reports other design rule violations (such as `max_capacitance`, `max_transition`, or `max_fanout`), would these violations affect grading?

Would such violations need to be fixed to avoid penalties, or is grading based only on the requirements explicitly listed on pp.7–9?

**TA Answer — 2026-10-25**

For this homework, only the requirements explicitly listed in the specifications (pp.7–9) will be considered for grading.

Therefore, violations such as `max_capacitance`, `max_transition`, or `max_fanout` will not directly affect your grade, as long as your design meets all the specifications, passes gate-level simulation without timing violations and the netlist contains no latch.

### Q28. Report Period With Reset-Only Violations

**Question**

My design meets the synthesis timing constraint at a clock period such as 5.0 ns (slack = 0.00 ns, MET).

During gate-level simulation with SDF annotation, I observed some setup/hold timing violations during the reset period (before `i_rst_n` is released). However, there are no timing violations after reset is released, and all test patterns pass.

Based on your response to Q13, is it acceptable to report 5.0 ns as the clock period in `report.txt`?

Example warning:

```text
$setuphold( posedge CK:2500, posedge RN:2256, limits: (245,-165) );
```

**TA Answer — 2026-10-26**

Yes, as mentioned in Question 13, timing violations that occur while `i_rst_n` is low are acceptable.

Therefore, you may report 5.0 ns in `report.txt`, as long as your synthesis slack is non-negative and all gate-level simulations pass without timing violations after reset is released.

### Q29. Clock Period Precision

**Question**

Is there any restriction on the precision of the clock period specified in `core_dc.sdc` and `report.txt`?

For example, can we use finer increments such as 0.01 ns (e.g., 4.95, 4.93 ns), as long as the design meets all synthesis timing and gate-level simulation requirements?

**TA Answer — 2026-10-26**

Yes, you may use finer clock period increments, such as 0.01 ns.

Just make sure the clock periods specified in `report.txt` satisfy all synthesis and gate-level simulation timing requirements.

### Q30. Synthesis Shell

**Question**

Would it be acceptable to synthesize my design with `dcnxt_shell` instead of `dc_shell-t`?

**TA Answer — 2026-10-26**

Yes, you may use `dcnxt_shell` instead of `dc_shell-t` for synthesis.

Just make sure you use the provided libraries and design constraints, and your design satisfies all synthesis and gate-level simulation requirements.

### Q31. Reset-Only Timing Violations

**Question**

我的 clock period 是 5 ns，官方 testbench 的 reset 在 1.25～14.75 ns 拉低。目前 log 摘要顯示的 `$setuphold` violation 發生在 7.5 ns，當時仍在 reset 期間。TB0～TB6 都 PASS，setup slack 為 0.00 ns（MET）、hold slack 為 +0.19 ns（MET），沒有 reported constraint violations。

Spec 寫的是「No timing violations or glitches in the gate-level simulation after reset」。若確認所有 timing violations 都只發生在 reset 期間，reset 解除後沒有違規，是否符合規定、不會因此扣分？還是整份 simulation log 都必須完全沒有 timing violation？

**TA Answer — 2026-10-26**

Yes, as long as there are no timing violations or glitches after reset is released, and your design satisfies all other specifications, these violations will not result in any penalties.

### Q32. Area Optimization

**Question**

Is it allowed to add `set_max_area 0` before `compile_ultra`?

**TA Answer — 2026-10-27**

Yes, you may use `set_max_area 0` in `syn.tcl` for area optimization.

### Q33. Stricter Clock Uncertainty

**Question**

Is it allowed to set the clock uncertainty to 0.12 ns (stricter than the original 0.1 ns)?

**TA Answer — 2026-10-27**

Yes, you may apply stricter clock uncertainty, as long as the original constraints are not relaxed or bypassed.

Just make sure your design still meets all synthesis and gate-level simulation requirements.

### Q34. Report Period Shorter Than Synthesis Period

**Question**

Following Q8: may the clock period in `report.txt` be shorter than the one in `core_dc.sdc`? For example, synthesize with 2.75 ns (setup slack non-negative, MET) and report 2.65 ns, as long as tb0–tb6 all pass gate-level simulation at 2.65 ns with no timing violations after reset is released.

The 0.1 ns clock uncertainty in the SDC leaves margin that the gate-level simulation does not include. Or must the period in `report.txt` be at least the synthesis period?

**TA Answer — 2026-10-27**

Yes, you may specify a shorter clock period in `report.txt` than the one used for synthesis in `core_dc.sdc`.

However, please make sure your design passes all gate-level simulations without timing violations after reset is released.

Remember that you are responsible for any timing violations or failures in the hidden patterns when using the clock period specified in `report.txt`.

### Q35. Critical Range

**Question**

Following Questions 3 and 35: in `syn.tcl`, may we add an optimization directive such as `set_critical_range 0.25 [current_design]` before `compile_ultra` (`core_dc.sdc` unchanged except the clock period)?

It does not change the clock, I/O delays, loads, or any timing requirement; it only tells DC to also optimize paths within 0.25 ns of the worst path, similar to `set_max_area`. Or does it count as modifying the design constraints?

**TA Answer — 2026-10-28**

Yes, you may use `set_critical_range` in `syn.tcl` for synthesis optimization, as it does not relax the original timing constraints.

### Q36. Restricting Library Cells

**Question**

Following Q3 and Q35: in `syn.tcl`, may we add `set_dont_use [get_lib_cells */DFFHQ*]` (or `*/ADDFH*`) before `compile_ultra`, so that DC does not use the high-speed DFFHQ flip-flops or ADDFH full adders?

`core_dc.sdc` is unchanged except the clock period. This only removes cells from DC's choices, so it can only make synthesis stricter, never looser: no timing requirement is relaxed, and the setup slack is still reported normally and must be non-negative.

**TA Answer — 2026-10-28**

Yes, you may use `set_dont_use` in `syn.tcl` to restrict the library cells used during synthesis, as long as your design still satisfies all synthesis and gate-level simulation requirements.

### Q37. SRAM Selection and Output Storage

**Question**

Is `sram_4096x8` the only one that can be used due to the 12-bit address width? Even four `sram_512x8` macros cannot hold all convolution results. Or should we deduce the answer based on the testbench and configuration?

**TA Answer — 2026-10-28**

No, you are not restricted to using `sram_4096x8`. You may use any of the provided SRAM macros, as long as your design satisfies all the specifications.

Also, the 12-bit output address does not mean you need to store all 4096 convolution results in SRAM. The results are written to the output memory through the output ports.

### Q38. Number of Valid Barcodes

**Question**

Does each row in both public and private images contain only one valid {Start C, K, W, End} sequence to be identified, or can there be two or more valid sequences in different positions, so the hardware should check the valid sequences repeating 10 times at the same position and discard others repeating less than 10 times?

The valid sequence requires K = 3, 4, 5 and W = 4, 8.

**TA Answer — 2026-10-28**

For valid configurations, there will be exactly one valid barcode in each image, with K ∈ {3, 4, 5} and W ∈ {4, 8}.

However, other barcode-like patterns may appear. Your design should be able to handle these situations.

### Q39. Pixel Number Format

**Question**

Are the 4096 8-bit inputs of an image in integer format? In other words, can they be converted to floating-point format directly without considering the position of the decimal point?

**TA Answer — 2026-10-28**

Yes, all 4096 input pixels are 8-bit unsigned integers (0–255), with no fractional bits.

You may convert them directly to floating-point values if needed. However, please make sure to use the specified fixed-point weight format and rounding behavior.

For RTL implementation, floating-point arithmetic is not required.

### Q40. Leakage Power Violation

**Question**

我在 HW3 的 Synthesis 使用 `compile_ultra` 時，`report_constraint -all_violators` 會出現以下 violation：

```text
max_leakage_power
Required = 0.00
Actual   = 555976640.00
(VIOLATED)
```

但改回一般的 `compile` 後，就不會出現這項 violation。我也沒有在 SDC 或 synthesis script 中額外設定 leakage power constraint。

這種由 `compile_ultra` 產生的 `max_leakage_power` violation 是否可以 waive？還是作業要求所有 constraint violations 都必須消除？

**TA Answer — 2026-10-28**

Yes, `max_leakage_power` violations can be waived in this homework.

As long as your design satisfies all the specifications, including non-negative setup slack and passing gate-level simulation without timing violations after reset, no penalty will be applied.

### Q41. Clock-Gating Network Optimization

**Question**

Following A15: if a design uses Design Compiler's clock gating (`compile_ultra -gate_clock`), may `syn.tcl` re-issue `set_dont_touch_network` for the clock with the `-no_propagate` option after sourcing `core_dc.sdc`, so that the inserted clock-gating cells can be sized and buffered by DC?

`core_dc.sdc` itself would stay unchanged except the clock period, and no timing value (clock period, uncertainty, latency, input/output delays) is changed. Is this considered a compile option or a design constraint?

**TA Answer — 2026-10-28**

Yes, you may try `set_dont_touch_network -no_propagate` in `syn.tcl` to optimize the clock-gating network, as long as the original timing constraints are not relaxed or bypassed.

### Q42A. Ideal vs Propagated Clock Analysis

**Question**

Related to Q41: may `syn.tcl` switch the timing analysis to propagated clocks after compilation (`set_clock_latency -source` with the original latency value from `core_dc.sdc`, then `set_propagated_clock`), so that STA also times the real clock path through the clock-gating cells?

This is stricter than the ideal-clock analysis, and the input/output constraints stay the same.

**TA Answer — 2026-10-28**

Please keep the original ideal-clock timing analysis for synthesis.

`set_propagated_clock` is generally used after Clock Tree Synthesis (CTS). Since CTS is not part of this homework, and you need to use this design to do APR in HW5, please do not change the clock analysis model in your submitted synthesis flow.

### Q42B. Standard-Cell Instantiation and Optimization Control

**Question**

Are the following allowed?

1. Directly instantiating standard cells from the provided library in RTL, such as `CMPR32X2` or `ADDFHX1`.
2. Using `set_dont_touch` on these instantiated cells.
3. Using `set_dont_retime` on selected pipeline registers.

**TA Answer — 2026-10-28**

Yes, all three methods are allowed for synthesis optimization.

For direct standard-cell instantiation, please make sure the required cell models are available and your design passes both RTL and gate-level simulations.

### Q43. Recording the Synthesis Shell

**Question**

According to Q30, we may use `dcnxt_shell` instead of `dc_shell-t` as long as we use the provided library and design constraints. However, the submitted files don't seem to have any place that records which shell was used. How can I deal with this problem?

**TA Answer — 2026-10-30**

Since your complete synthesis results are already included in your ADFP submission, we will use those results for reference.

Therefore, you don't need to submit additional files to indicate which synthesis tool you used.

If we encounter any issues reproducing or verifying your synthesis results, we will contact you by email for clarification.

Just make sure all your submitted files are consistent and satisfy the specifications.

### Q44. Multicycle and False Paths

**Question**

Following A15 and A33: may `syn.tcl` add `set_false_path` (or `set_multicycle_path`) on paths that are functionally never exercised within one cycle, for example from configuration registers that stay constant after the barcode is decoded?

`core_dc.sdc` stays unchanged except the clock period, the setup slack must still be non-negative on all remaining paths, and all gate-level simulations must pass with no timing violation after reset. Or does this count as relaxing the original timing constraints?

**TA Answer — 2026-11-05**

You may use `set_multicycle_path` for paths that are truly multicycle by design.

For `set_false_path`, please ensure it is only applied to paths that are truly false. Simply keeping configuration registers constant after decoding does not necessarily make their paths false.

Just make sure your design satisfies all synthesis and gate-level simulation requirements.

### Q45. Mixed-Reset SpyGlass Warning

**Question**

I encountered the following warning in SpyGlass:

```text
STARC05-1.3.1.3: Asynchronous reset signal used as non-reset/synchronous-reset signal.
```

I believe this is because I use the same reset signal as an asynchronous reset in one module and a synchronous reset in another module. Is it an acceptable warning?

**TA Answer — 2026-11-06（編輯於 16:23）**

Yes, the warning is acceptable for HW3; SpyGlass linting is only for reference and does not affect your grade.

Using synchronous and asynchronous resets in different internal modules is allowed, as long as all outputs satisfy the reset requirements and your design passes synthesis and gate-level simulation.