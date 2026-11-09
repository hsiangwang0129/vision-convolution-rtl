# Phase 07：ADFP Server Lint 與 RTL 回歸

## 1. 本輪目標與已知狀態

Phase 06 本機 Icarus 已完成官方 tb0～tb6、六模式整張影像獨立驗證與六組 reset／恢復測試。現在換課程 ADFP server 跑 SpyGlass lint 與 VCS RTL 回歸，不直接開始修改效能或宣稱 gate 通過。

下列指令依現有 [lint.tcl](../1151_hw3/01_RTL/lint.tcl)、[02_lint](../1151_hw3/01_RTL/02_lint)、[01_run](../1151_hw3/01_RTL/01_run) 與 [rtl_01.f](../1151_hw3/01_RTL/rtl_01.f) 整理。尚未在 ADFP server 實際執行；工具版本、license 與課程環境初始化需由 server 確認，不猜測 source 路徑。

本輪已修正 rtl_01.f：停用未使用的 sram_512x8，改載入 core 實際使用的 sram_4096x8。修正後已在本機透過 -f rtl_01.f 重跑官方 tb1，完整 golden PASS、Total SPEC Error: 0。core RTL 未修改。

## 2. 要帶哪些檔案？

建議直接傳完整 1151_hw3 到 server 的獨立工作目錄，避免漏掉被 Git 忽略的 SRAM library 或 patterns，也避免覆蓋原本的課程工作目錄。

| 用途 | 必要檔案 |
| --- | --- |
| RTL 與 reader | [core.v](../1151_hw3/01_RTL/core.v)，source_pixel_reader 已在同一檔案 |
| Lint | [lint.tcl](../1151_hw3/01_RTL/lint.tcl)、[02_lint](../1151_hw3/01_RTL/02_lint) |
| 官方模擬 | [rtl_01.f](../1151_hw3/01_RTL/rtl_01.f)、[01_run](../1151_hw3/01_RTL/01_run)、[testbench.v](../1151_hw3/00_TESTBED/testbench.v)、[PATTERNS 目錄](../1151_hw3/00_TESTBED/PATTERNS) |
| 自製 TB | [test_barcode_start.v](../1151_hw3/local_tests/test_barcode_start.v)、[test_loader.v](../1151_hw3/local_tests/test_loader.v) |
| SRAM 模擬 | [sram_4096x8.v](../1151_hw3/sram_4096x8/sram_4096x8.v) |
| Lint library | 三個 SRAM 目錄內各自的 slow_syn.lib，目前 lint.tcl 三套都會讀取 |
| 後續合成 | SRAM slow_syn.db 與既有 02_SYN 設定，一起保留；本輪不執行合成 |

本機已確認三套 SRAM 的 .v／.lib／.db 都存在。Git clone 不保證會帶到被忽略的檔案；以下 rsync 不使用 Git 的 ignore 規則，也不使用 --delete。

## 3. 在 Mac 上傳並登入

把 YOUR_ACCOUNT／YOUR_ADFP_HOST 換成自己的帳號與實際課程主機名稱。密碼或 SSH passphrase 直接在自己的 terminal 輸入，不貼進聊天。

```bash
cd "/Users/shawn/Desktop/CVSD/HW/HW3"
REMOTE='YOUR_ACCOUNT@YOUR_ADFP_HOST'

ssh "$REMOTE" 'mkdir -p "$HOME/HW3_phase06/1151_hw3"'
rsync -av --exclude='simv*' --exclude='csrc*/' --exclude='*.fsdb' \
  1151_hw3/ "$REMOTE:HW3_phase06/1151_hw3/"

ssh "$REMOTE"
```

這個位置專供此次驗證；若以前已使用相同目錄，先確認其中沒有要保留的不同版本，或將 HW3_phase06 換成新的目錄名稱。rsync 會更新同名檔案，不會刪除 server 的額外檔案。

## 4. Server 環境檢查

先依課程文件完成原本 shell 所需的環境設定。若原本是 tcsh，先用課程的 tcsh 設定載入工具，再進 bash，讓以下迴圈與 log 指令語法一致。不要任意 source 一個猜測的 setup 檔。

```bash
bash
cd "$HOME/HW3_phase06/1151_hw3/01_RTL"

uname -s -m
command -v vcs
command -v sg_shell

ls -l core.v rtl_01.f lint.tcl
ls -l ../00_TESTBED/testbench.v ../local_tests/test_barcode_start.v
ls -l ../sram_4096x8/sram_4096x8.v
ls -l ../sram_256x8/sram_256x8_slow_syn.lib \
  ../sram_512x8/sram_512x8_slow_syn.lib \
  ../sram_4096x8/sram_4096x8_slow_syn.lib

mkdir -p logs
set -o pipefail
```

如果 command -v 沒有找到工具，或 library 不存在，先停止並處理環境／上傳問題。License 失敗不是 RTL lint 違規；目前無法從本機得知你的課程 license 或初始化設定。

所有後續指令都在 01_RTL 執行，因為 $readmemh 與 file list 使用相對路徑。

## 5. 跑 SpyGlass Lint

```bash
sg_shell -tcl lint.tcl 2>&1 | tee logs/lint_console.log

ls -l spyglass_violations.rpt
sed -n '1,200p' spyglass_violations.rpt
```

第一行也等價於 sh 02_lint，再另行保存 console log。原始腳本沒有 shebang，不必依賴 chmod 或直接 ./02_lint。

現有 lint.tcl 會做：讀 core.v → 讀三套 SRAM gateslib → top=core → link_design → lint/lint_rtl → 匯出報告。

| 內容 | 意義 |
| --- | --- |
| read_file -type verilog | 讀取要驗證的可合成 RTL |
| read_file -type gateslib | 讓 SpyGlass 認得 SRAM macro 與介面 |
| set_option top core | 檢查硬體 core，不是 testbed |
| link_design -force | 解析模組連接；需確認沒有無法解析的 macro |
| current_goal lint/lint_rtl | 執行課程提供的 lint goal |
| spyglass_violations.rpt | 匯出的違規清單；不是工具啟動成功就代表零違規 |

RTL lint **不需要 TB 或 PATTERNS**。不要把自製 TB 的 force、initial、$readmemh 或 scoreboard 加進 lint 設計來源；那些是模擬用，不是要合成的硬體。

報告通常同時在目前目錄與 spyglass-1/core/lint/lint_rtl/spyglass_reports 下。若沒有產生目前目錄的報告，先讀 console：可能是初始化、library、link、goal 或報告路徑失敗，不能當成 lint 通過。

先處理讀檔／語法／link／fatal／error，再逐條檢查 warning。特別注意 latch、多重驅動、位寬截斷、signed／unsigned、未驅動訊號；不要為了讓清單變短直接 waiver 或批次改 RTL。

## 6. VCS 官方 TB：先單跑 tb1

```bash
vcs -full64 -sverilog +v2k +notimingcheck -debug_access+all \
  -timescale=1ns/1ps -top testbed -f rtl_01.f \
  +define+tb1 +define+CYCLE=5.0 \
  -o simv_tb1 -l logs/compile_tb1.log \
  && ./simv_tb1 -l logs/run_tb1.log

grep -E 'Case:|Result writes:|Execution cycles:|ALL DATA PASS|Total SPEC Error' \
  logs/run_tb1.log
```

原本課程腳本的簡短用法是：

```bash
sh 01_run tb1 5.0
```

01_run 使用 vcs -R，編譯完立即執行；第一個參數選 tbN，第二個參數設定 CYCLE。建議正式回歸使用上方分開編譯／執行的版本，保留每組 log 並明確指定頂層。

5.0ns 是本機回歸使用的模擬週期，不是已達成的 gate clock。此次不加 SDF 或 FSDB define，避免誤做 gate annotation 或遇到未設定的 Verdi／FSDB PLI；之後需波形時再依課程環境加入。

## 7. VCS 官方 TB：完整 tb0～tb6

每一組獨立編譯，因為 tbN 是 compile-time define，不能只在 simv 執行時更換案例。全部循序執行，不要同時共用編譯產物。

```bash
passed_cases=0
for pattern in 0 1 2 3 4 5 6; do
  if ! vcs -full64 -sverilog +v2k +notimingcheck -debug_access+all \
    -timescale=1ns/1ps -top testbed -f rtl_01.f \
    "+define+tb${pattern}" +define+CYCLE=5.0 \
    -o "simv_tb${pattern}" -l "logs/compile_tb${pattern}.log"; then
    printf 'COMPILE FAIL: tb%s\n' "$pattern"
    break
  fi
  if ! "./simv_tb${pattern}" -l "logs/run_tb${pattern}.log"; then
    printf 'SIMULATION FAIL: tb%s\n' "$pattern"
    break
  fi
  if ! grep -q 'ALL DATA PASS' "logs/run_tb${pattern}.log" || \
     ! grep -q 'Total SPEC Error: 0' "logs/run_tb${pattern}.log"; then
    printf 'RESULT CHECK FAIL: tb%s\n' "$pattern"
    break
  fi
  passed_cases=$((passed_cases + 1))
done
printf 'Official cases passed: %s / 7\n' "$passed_cases"
```

官方 TB 失敗可能仍使用 $finish，程序 exit code 為 0，所以必須同時檢查文字結果，不能只看 shell 沒有報錯。

tb0 是非法條碼，不預期卷積輸出；tb1～tb6 合法模式應各有 4096 筆結果、ALL DATA PASS 與 Total SPEC Error: 0。tb1～tb4 的權重檔少於宣告陣列 25 格，可能出現既有短檔警告，仍需依有效權重數與最後比對結果判斷。

## 8. VCS 自製整合 Reset TB

此 top 直接例化 core，自帶多輪 driver，讀取官方 patterns／golden；不需要再編入官方 testbench，也不需要 tbN define。

```bash
vcs -full64 -sverilog +v2k +notimingcheck -debug_access+all \
  -timescale=1ns/1ps -top integrated_reset_tb \
  ../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v \
  -o simv_reset -l logs/compile_reset.log \
  && ./simv_reset -l logs/run_reset.log

grep -F 'PASS: integrated asynchronous reset' logs/run_reset.log
```

預期六組跨模式恢復都 PASS，最終摘要包含 24576 recovered golden outputs。它也會檢查每輪 DONE 的 20 拍保持。此 TB 的 clock 固定為 5ns，不依賴官方 CYCLE macro；整輪模擬時間約 8.86ms，不要因超過官方單輪時間就提前中止。

## 9. VCS 自製整張影像 Wrapper

若要在 VCS 保留逐點內部握手與獨立 reference 檢查，可再執行此 top。此例是 tb1；切換其他模式需重新編譯。

```bash
vcs -full64 -sverilog +v2k +notimingcheck -debug_access+all \
  -timescale=1ns/1ps -top public_image_walk_tb \
  -f rtl_01.f ../local_tests/test_barcode_start.v \
  +define+tb1 +define+CYCLE=5.0 \
  -o simv_walk_tb1 -l logs/compile_walk_tb1.log \
  && ./simv_walk_tb1 -l logs/run_walk_tb1.log

grep -F 'PASS: image walk' logs/run_walk_tb1.log
```

此 Wrapper 會在官方完整 golden 比對前自行結束，因此不能取代第 7 節的官方 testbed 回歸。-top public_image_walk_tb 必須明確指定，避免同時啟動其他獨立 TB。

## 10. 可選的局部 TB 命令

要重現 reader 或 MAC 局部問題時使用，不需每次 lint 前全部重跑。以下先示範 pixel_reader_tb：

```bash
vcs -full64 -sverilog +v2k +notimingcheck \
  -timescale=1ns/1ps -top pixel_reader_tb \
  ../local_tests/test_loader.v core.v ../sram_4096x8/sram_4096x8.v \
  -o simv_reader -l logs/compile_reader.log \
  && ./simv_reader -l logs/run_reader.log
```

| 頂層 -top | TB 來源 | 檢查內容 |
| --- | --- | --- |
| loader_tb | test_loader.v | 影像載入、SRAM 讀回、掃描 pixel |
| pixel_reader_tb | test_loader.v | 獨立 reader／padding／reset |
| point_mac_tb | test_barcode_start.v | 隔離 MAC 的 13 個案例 |
| reader_mac_tb | test_barcode_start.v | reader／pending／MAC 串接 |
| tap_walk_tb | test_barcode_start.v | 不同輸出座標與 tap 走訪 |
| sram_handoff_tb | test_barcode_start.v | 真正 core SRAM 的掃描交接 |
| auto_first_point_tb | test_barcode_start.v | 六模式第一點自動啟動前段 |

將範例的頂層、TB 來源與 simv／log 名稱一起替換即可；來源皆位於 ../local_tests。上述局部 TB 不需要官方 testbench；所有 top 必須明確指定。局部 TB 內有隔離用 force，和本輪 lint 的可合成 RTL 是不同範圍。

## 11. 帶回哪些結果？

先提供目前目錄的 spyglass_violations.rpt 與 logs/lint_console.log。若 VCS 失敗，另提供該組 compile／run log，不只提供最後一行。

也可以在 Mac 另一個 terminal 下載到新目錄。REMOTE 若不在該 terminal，需重新設定：

```bash
REMOTE='YOUR_ACCOUNT@YOUR_ADFP_HOST'
REPORT_DIR="$HOME/Desktop/HW3_ADFP_reports_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$REPORT_DIR"
scp "$REMOTE:HW3_phase06/1151_hw3/01_RTL/spyglass_violations.rpt" "$REPORT_DIR/"
scp -r "$REMOTE:HW3_phase06/1151_hw3/01_RTL/logs" "$REPORT_DIR/"
```

本輪通關條件是 lint 報告逐條確認、VCS 官方 7 組與自製 reset TB 正確完成；Wrapper 與局部 TB 用於補強或定位。尚未在 server 跑完之前，不將階段 7 勾選，也不把本機 file list 的 PASS 寫成 VCS／SpyGlass PASS。