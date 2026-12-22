#!/usr/bin/env bash
set -Eeuo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# ============================================================
# MINI SIMT CORE REGRESSION SUITE
# Uses one generic simt_ipdom_lookup.v module and loadable
# branch/JOIN metadata memory files.
# ============================================================

PASS_COUNT=0
FAIL_COUNT=0
LOG_DIR="build/logs"
BRANCH_METADATA="build/metadata/simt_branch_metadata.mem"
JOIN_METADATA="build/metadata/simt_join_metadata.mem"

mkdir -p "$LOG_DIR" build/metadata build/kernels build/waveforms build/reports

# ------------------------------------------------------------
# Common RTL sources
# ------------------------------------------------------------

COMMON_SOURCES=(
    rtl/simt_decoder.v
    rtl/simt_alu.v
    rtl/simt_lane.v
    rtl/simt_core.v
    rtl/simt_data_memory.v
    rtl/simt_thread_mask.v
    rtl/simt_split.v
    rtl/ipdom_stack.v
    rtl/simt_join_control.v
    rtl/simt_divergence_controller.v
    rtl/simt_pc.v
    rtl/simt_instruction_memory.v
    rtl/simt_frontend.v
    rtl/simt_decode_stage.v
    rtl/simt_frontend_decode.v
    rtl/simt_execute_stage.v
    rtl/simt_masked_execute.v
    rtl/simt_branch_compare.v
    rtl/simt_branch_execute.v
    rtl/simt_cfg_controller.v
    rtl/simt_branch_control.v
    rtl/simt_control_flow.v
    rtl/simt_branch_divergence.v
    rtl/simt_execution_top.v
    rtl/simt_metrics.v
    rtl/simt_ipdom_lookup.v
    rtl/simt_top.v
)

pass() {
    echo "[PASS] $1"
    PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
    echo "[FAIL] $1"
    FAIL_COUNT=$((FAIL_COUNT + 1))
}

check_files() {
    local missing=0
    for file in "$@"; do
        if [[ ! -f "$file" ]]; then
            echo "Missing required file: $file"
            missing=1
        fi
    done
    return "$missing"
}

check_common_sources() {
    local missing=0
    for file in "${COMMON_SOURCES[@]}"; do
        if [[ ! -f "$file" ]]; then
            echo "Missing RTL source: $file"
            missing=1
        fi
    done
    return "$missing"
}

# ------------------------------------------------------------
# Empty metadata files
#
# Used by kernels/tests that do not execute divergent branches.
# The generic RTL initializes unused table entries to all ones.
# ------------------------------------------------------------

write_empty_metadata() {
    printf '%s\n' "ffffffffffffffff" > "$BRANCH_METADATA"
    printf '%s\n' "ffffffffffffffffffffffff" > "$JOIN_METADATA"
}

# ------------------------------------------------------------
# Compile and run a testbench
# ------------------------------------------------------------

run_testbench() {
    local test_name="$1"
    local testbench="$2"
    local expected_marker="$3"

    local executable="$LOG_DIR/${test_name}.out"
    local compile_log="$LOG_DIR/${test_name}_compile.log"
    local simulation_log="$LOG_DIR/${test_name}_simulation.log"

    echo
    echo "----------------------------------------"
    echo "Running: $test_name"
    echo "----------------------------------------"

    if ! iverilog -g2012 \
        -s "$(basename "${testbench%.v}")" \
        -o "$executable" \
        "${COMMON_SOURCES[@]}" \
        "$testbench" \
        >"$compile_log" 2>&1; then
        cat "$compile_log"
        fail "$test_name - compilation"
        return
    fi

    if ! vvp "$executable" >"$simulation_log" 2>&1; then
        cat "$simulation_log"
        fail "$test_name - simulation"
        return
    fi

    cat "$simulation_log"

    if grep -Fq "$expected_marker" "$simulation_log"; then
        pass "$test_name"
    else
        echo "Expected marker not found: $expected_marker"
        fail "$test_name - expected marker missing"
    fi
}

# ------------------------------------------------------------
# Negative test:
# Missing IPDOM metadata must cause a runtime fatal.
# ------------------------------------------------------------

run_missing_ipdom_test() {
    local test_name="MISSING_IPDOM"
    local testbench="testbench/kernels/simt_missing_ipdom_tb.v"
    local executable="$LOG_DIR/${test_name}.out"
    local compile_log="$LOG_DIR/${test_name}_compile.log"
    local simulation_log="$LOG_DIR/${test_name}_simulation.log"

    if ! check_files "$testbench"; then
        fail "$test_name - testbench missing"
        return
    fi

    write_empty_metadata

    if ! iverilog -g2012 \
        -s simt_missing_ipdom_tb \
        -o "$executable" \
        "${COMMON_SOURCES[@]}" \
        "$testbench" \
        >"$compile_log" 2>&1; then
        cat "$compile_log"
        fail "$test_name - compilation"
        return
    fi

    local simulation_status=0
    vvp "$executable" >"$simulation_log" 2>&1 \
        || simulation_status=$?

    cat "$simulation_log"

    if [[ "$simulation_status" -ne 0 ]] &&
       grep -Fq "Cannot execute divergent split without IPDOM metadata" "$simulation_log"; then
        pass "$test_name - expected fatal detected"
    else
        echo "Expected a nonzero exit and the missing-IPDOM fatal message."
        echo "Simulation exit status: $simulation_status"
        fail "$test_name - expected fatal was not detected"
    fi
}

# ------------------------------------------------------------
# Negative test:
# Divergent split when IPDOM stack is full must cause a runtime fatal.
# ------------------------------------------------------------

run_stack_overflow_test() {
    local test_name="STACK_OVERFLOW"
    local testbench="testbench/kernels/simt_stack_overflow_tb.v"
    local executable="$LOG_DIR/${test_name}.out"
    local compile_log="$LOG_DIR/${test_name}_compile.log"
    local simulation_log="$LOG_DIR/${test_name}_simulation.log"

    if ! check_files "$testbench"; then
        fail "$test_name - testbench missing"
        return
    fi

    write_empty_metadata

    if ! iverilog -g2012 \
        -s simt_stack_overflow_tb \
        -o "$executable" \
        "${COMMON_SOURCES[@]}" \
        "$testbench" \
        >"$compile_log" 2>&1; then
        cat "$compile_log"
        fail "$test_name - compilation"
        return
    fi

    local simulation_status=0
    vvp "$executable" >"$simulation_log" 2>&1 \
        || simulation_status=$?

    cat "$simulation_log"

    if [[ "$simulation_status" -ne 0 ]] &&
       grep -Fq "IPDOM stack overflow on divergent split" "$simulation_log"; then
        pass "$test_name - expected fatal detected"
    else
        echo "Expected a nonzero exit and the stack-overflow fatal message."
        echo "Simulation exit status: $simulation_status"
        fail "$test_name - expected fatal was not detected"
    fi
}

# ============================================================
# START REGRESSION
# ============================================================

echo
echo "============================================================"
echo "          MINI SIMT CORE REGRESSION SUITE"
echo "          LOADABLE IPDOM METADATA FLOW"
echo "============================================================"

# ------------------------------------------------------------
# 1. Required tools
# ------------------------------------------------------------

echo
echo "[1/13] Checking required tools..."

for tool in python3 iverilog vvp; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Required tool not found: $tool"
        exit 1
    fi
done

pass "Required tools available"

# ------------------------------------------------------------
# 2. RTL and metadata tool files
# ------------------------------------------------------------

echo
echo "[2/13] Checking RTL and metadata tool files..."

if check_common_sources && check_files \
    tools/assembler.py \
    tools/simt_ipdom_analyzer.py \
    tools/simt_ipdom_to_mem.py \
    scripts/build_simt_kernel.sh \
    tools/simt_performance_analyzer.py; then
    pass "RTL and metadata tool files present"
else
    echo "One or more required files are missing."
    exit 1
fi

# ------------------------------------------------------------
# 3. Python tests
# ------------------------------------------------------------

echo
echo "[3/13] Running Python tests..."

PYTHON_LOG="$LOG_DIR/python_tests.log"

if python3 -m unittest discover -s tools -p 'test_*.py' -v >"$PYTHON_LOG" 2>&1; then
    cat "$PYTHON_LOG"
    pass "Python unit tests"
else
    cat "$PYTHON_LOG"
    fail "Python unit tests"
fi

# ------------------------------------------------------------
# 4. Uniform kernel
# ------------------------------------------------------------

echo
echo "[4/13] Running uniform kernel test..."

if check_files testbench/kernels/simt_uniform_kernel_runner_tb.v kernels/simt_uniform_kernel.asm; then
    write_empty_metadata

    if python3 tools/assembler.py kernels/simt_uniform_kernel.asm \
        -o build/kernels/simt_uniform_kernel.hex \
        --listing "$LOG_DIR/simt_uniform_kernel.lst" \
        >"$LOG_DIR/uniform_assembler.log" 2>&1; then
        run_testbench \
            "UNIFORM_KERNEL" \
            "testbench/kernels/simt_uniform_kernel_runner_tb.v" \
            "ALL ASSEMBLED UNIFORM KERNEL CHECKS PASSED"
    else
        cat "$LOG_DIR/uniform_assembler.log"
        fail "UNIFORM_KERNEL - assembly"
    fi
else
    fail "UNIFORM_KERNEL - required files missing"
fi

# ------------------------------------------------------------
# 5. Divergent kernel
#
# scripts/build_simt_kernel.sh generates and loads this kernel's
# branch/JOIN metadata memory files before simulation.
# ------------------------------------------------------------

echo
echo "[5/13] Running divergent kernel test..."

if check_files testbench/kernels/simt_divergent_kernel_runner_tb.v kernels/simt_divergent_kernel.asm; then
    if bash ./scripts/build_simt_kernel.sh kernels/simt_divergent_kernel.asm \
        >"$LOG_DIR/divergent_build.log" 2>&1; then
        cat "$LOG_DIR/divergent_build.log"
        run_testbench \
            "DIVERGENT_KERNEL" \
            "testbench/kernels/simt_divergent_kernel_runner_tb.v" \
            "ALL ASSEMBLED DIVERGENT KERNEL CHECKS PASSED"
    else
        cat "$LOG_DIR/divergent_build.log"
        fail "DIVERGENT_KERNEL - build"
    fi
else
    fail "DIVERGENT_KERNEL - required files missing"
fi

# ------------------------------------------------------------
# 6. Nested divergent kernel
# ------------------------------------------------------------

echo
echo "[6/13] Running nested divergent kernel test..."

if check_files testbench/kernels/simt_nested_kernel_runner_tb.v kernels/simt_nested_kernel.asm; then
    if bash ./scripts/build_simt_kernel.sh kernels/simt_nested_kernel.asm \
        >"$LOG_DIR/nested_build.log" 2>&1; then
        cat "$LOG_DIR/nested_build.log"
        run_testbench \
            "NESTED_DIVERGENT_KERNEL" \
            "testbench/kernels/simt_nested_kernel_runner_tb.v" \
            "ALL ASSEMBLED NESTED KERNEL CHECKS PASSED"
    else
        cat "$LOG_DIR/nested_build.log"
        fail "NESTED_DIVERGENT_KERNEL - build"
    fi
else
    fail "NESTED_DIVERGENT_KERNEL - required files missing"
fi

# ------------------------------------------------------------
# 7. Uniform branch and JOIN ownership regression
#
# Self-contained: ensures nested kernel HEX and metadata exist.
# ------------------------------------------------------------

echo
echo "[7/13] Running uniform branch JOIN regression..."

if check_files testbench/kernels/simt_uniform_branch_tb.v kernels/simt_nested_kernel.asm; then
    bash ./scripts/build_simt_kernel.sh kernels/simt_nested_kernel.asm \
        >"$LOG_DIR/uniform_branch_setup.log" 2>&1 || true
fi

if check_files testbench/kernels/simt_uniform_branch_tb.v build/kernels/simt_nested_kernel.hex \
    "$BRANCH_METADATA" "$JOIN_METADATA"; then
    run_testbench \
        "UNIFORM_BRANCH_JOIN" \
        "testbench/kernels/simt_uniform_branch_tb.v" \
        "ALL UNIFORM BRANCH JOIN TESTS PASSED"
else
    fail "UNIFORM_BRANCH_JOIN - required files missing"
fi

# ------------------------------------------------------------
# 8. Kernel halt regression
# ------------------------------------------------------------

echo
echo "[8/13] Running kernel halt regression..."

write_empty_metadata

if check_files testbench/kernels/simt_kernel_halt_tb.v; then
    run_testbench \
        "KERNEL_HALT" \
        "testbench/kernels/simt_kernel_halt_tb.v" \
        "ALL KERNEL HALT TESTS PASSED"
else
    fail "KERNEL_HALT - testbench missing"
fi

# ------------------------------------------------------------
# 9. Illegal instruction handling regression
# ------------------------------------------------------------

echo
echo "[9/13] Running illegal instruction regression..."

write_empty_metadata

if check_files testbench/kernels/simt_illegal_instruction_tb.v; then
    run_testbench \
        "ILLEGAL_INSTRUCTION" \
        "testbench/kernels/simt_illegal_instruction_tb.v" \
        "ALL ILLEGAL INSTRUCTION TESTS PASSED (24 cases)"
else
    fail "ILLEGAL_INSTRUCTION - testbench missing"
fi

# ------------------------------------------------------------
# 10. Lane ID execution regression
# ------------------------------------------------------------

echo
echo "[10/13] Running lane ID regression..."

write_empty_metadata

if check_files testbench/kernels/simt_lane_id_tb.v; then
    run_testbench \
        "LANE_ID" \
        "testbench/kernels/simt_lane_id_tb.v" \
        "ALL LANE ID TESTS PASSED"
else
    fail "LANE_ID - testbench missing"
fi

# ------------------------------------------------------------
# 11. Vector addition kernel regression
# ------------------------------------------------------------

echo
echo "[11/13] Running eight-lane vector addition kernel..."

write_empty_metadata

if check_files tools/assembler.py kernels/simt_vector_add.asm testbench/kernels/simt_vector_add_tb.v; then
    if python3 tools/assembler.py kernels/simt_vector_add.asm \
        -o build/kernels/simt_vector_add.hex \
        --listing "$LOG_DIR/simt_vector_add.lst" \
        >"$LOG_DIR/vector_add_assembler.log" 2>&1; then
        cat "$LOG_DIR/vector_add_assembler.log"
        run_testbench \
            "VECTOR_ADD" \
            "testbench/kernels/simt_vector_add_tb.v" \
            "ALL VECTOR ADD TESTS PASSED"
    else
        cat "$LOG_DIR/vector_add_assembler.log"
        fail "VECTOR_ADD - assembly"
    fi
else
    fail "VECTOR_ADD - required source file missing"
fi

# ------------------------------------------------------------
# 12. Controller unit test and negative test
# ------------------------------------------------------------

echo
echo "[12/13] Running divergence controller and negative tests..."

write_empty_metadata

run_testbench \
    "DIVERGENCE_CONTROLLER" \
    "testbench/unit/divergence_controller_tb.v" \
    "ONE-LEVEL DIVERGENCE TEST COMPLETE"

run_testbench \
    "IPDOM_LOOKUP" \
    "testbench/unit/simt_ipdom_lookup_tb.v" \
    "ALL LOADABLE IPDOM LOOKUP TESTS PASSED"

run_testbench \
    "LSU_SCRATCHPAD" \
    "testbench/kernels/simt_lsu_tb.v" \
    "ALL LW/SW SCRATCHPAD TESTS PASSED"

run_missing_ipdom_test
run_stack_overflow_test

# ------------------------------------------------------------
# 13. SIMT performance analysis
# ------------------------------------------------------------

echo
echo "[13/13] Validating kernel metrics and generating performance reports..."

REPORT_DIR="build/reports"
if [[ "${UPDATE_REPORTS:-0}" -eq 1 ]]; then
    REPORT_DIR="reports"
fi

if [[ "$FAIL_COUNT" -eq 0 ]]; then
    if python3 tools/simt_performance_analyzer.py \
        --log-dir "$LOG_DIR" \
        --lanes 8 \
        --csv "$REPORT_DIR/simt_performance.csv" \
        --markdown "$REPORT_DIR/simt_performance_report.md"; then
        pass "SIMT performance analysis"
    else
        fail "SIMT performance analysis"
    fi
else
    echo "[SKIP] Performance analysis skipped because earlier regression stages failed."
fi

# ------------------------------------------------------------
# 14. Additional unit & integration testbenches
# ------------------------------------------------------------

echo
echo "[14/14] Running extended unit and integration testbenches..."

UNIT_TBS=(
    "testbench/unit/alu_tb.v:simt_alu_tb"
    "testbench/unit/branch_compare_tb.v:simt_branch_compare_tb"
    "testbench/unit/branch_control_tb.v:simt_branch_control_tb"
    "testbench/unit/branch_divergence_tb.v:simt_branch_divergence_tb"
    "testbench/unit/branch_execute_tb.v:simt_branch_execute_tb"
    "testbench/unit/cfg_controller_tb.v:cfg_controller_tb"
    "testbench/unit/control_flow_tb.v:simt_control_flow_tb"
    "testbench/unit/core_tb.v:simt_core_tb"
    "testbench/unit/decode_stage_tb.v:simt_decode_stage_tb"
    "testbench/unit/decoder_tb.v:simt_decoder_tb"
    "testbench/unit/execute_stage_tb.v:simt_execute_stage_tb"
    "testbench/unit/execution_top_tb.v:simt_execution_top_tb"
    "testbench/unit/frontend_decode_tb.v:simt_frontend_decode_tb"
    "testbench/unit/frontend_tb.v:simt_frontend_tb"
    "testbench/unit/instruction_memory_tb.v:simt_instruction_memory_tb"
    "testbench/unit/ipdom_stack_tb.v:ipdom_stack_tb"
    "testbench/unit/join_control_tb.v:simt_join_control_tb"
    "testbench/unit/lane_tb.v:simt_lane_tb"
    "testbench/unit/masked_execute_tb.v:simt_masked_execute_tb"
    "testbench/unit/nested_divergence_tb.v:nested_divergence_tb"
    "testbench/unit/pc_tb.v:simt_pc_tb"
    "testbench/unit/simt_metrics_tb.v:simt_metrics_tb"
    "testbench/unit/thread_mask_tb.v:simt_thread_mask_tb"
)

for entry in "${UNIT_TBS[@]}"; do
    tb_file="${entry%%:*}"
    tb_mod="${entry##*:}"
    tb_name="UNIT_${tb_mod}"
    if iverilog -g2012 -s "$tb_mod" -o "$LOG_DIR/${tb_name}.out" "${COMMON_SOURCES[@]}" "$tb_file" >"$LOG_DIR/${tb_name}_compile.log" 2>&1 \
       && vvp "$LOG_DIR/${tb_name}.out" >"$LOG_DIR/${tb_name}_simulation.log" 2>&1; then
        pass "$tb_name"
    else
        fail "$tb_name"
    fi
done

# Integration testbenches (divergent metadata for PC 0x04 benches; nested metadata for PC 0x00 benches)
if python3 tools/simt_ipdom_analyzer.py kernels/simt_divergent_kernel.asm -o build/metadata/simt_divergent_kernel.ipdom >/dev/null 2>&1 \
   && python3 tools/simt_ipdom_to_mem.py build/metadata/simt_divergent_kernel.ipdom \
      --branch-out "$BRANCH_METADATA" --join-out "$JOIN_METADATA" >/dev/null 2>&1; then
    cp "$BRANCH_METADATA" build/metadata/bench_div_branch.mem
    cp "$JOIN_METADATA" build/metadata/bench_div_join.mem
    for entry in \
        "testbench/integration/simt_execution_integration_tb.v:simt_execution_integration_tb" \
        "testbench/integration/simt_masked_execution_tb.v:simt_masked_execution_tb" \
        "testbench/integration/simt_metrics_integration_tb.v:simt_metrics_integration_tb"; do
        tb_file="${entry%%:*}"
        tb_mod="${entry##*:}"
        tb_name="INT_${tb_mod}"
        if iverilog -g2012 -s "$tb_mod" -o "$LOG_DIR/${tb_name}.out" "${COMMON_SOURCES[@]}" "$tb_file" >"$LOG_DIR/${tb_name}_compile.log" 2>&1 \
           && vvp "$LOG_DIR/${tb_name}.out" >"$LOG_DIR/${tb_name}_simulation.log" 2>&1; then
            pass "$tb_name"
        else
            fail "$tb_name"
        fi
    done
else
    fail "Integration testbenches - divergent metadata setup"
fi

if python3 tools/simt_ipdom_analyzer.py kernels/simt_nested_kernel.asm -o build/metadata/simt_nested_kernel.ipdom >/dev/null 2>&1 \
   && python3 tools/simt_ipdom_to_mem.py build/metadata/simt_nested_kernel.ipdom \
      --branch-out "$BRANCH_METADATA" --join-out "$JOIN_METADATA" >/dev/null 2>&1; then
    cp "$BRANCH_METADATA" build/metadata/bench_nest_branch.mem
    cp "$JOIN_METADATA" build/metadata/bench_nest_join.mem
    for entry in \
        "testbench/integration/simt_top_tb.v:simt_top_tb"; do
        tb_file="${entry%%:*}"
        tb_mod="${entry##*:}"
        tb_name="INT_${tb_mod}"
        if iverilog -g2012 -s "$tb_mod" -o "$LOG_DIR/${tb_name}.out" "${COMMON_SOURCES[@]}" "$tb_file" >"$LOG_DIR/${tb_name}_compile.log" 2>&1 \
           && vvp "$LOG_DIR/${tb_name}.out" >"$LOG_DIR/${tb_name}_simulation.log" 2>&1; then
            pass "$tb_name"
        else
            fail "$tb_name"
        fi
    done
else
    fail "Integration testbenches - nested metadata setup"
fi

# simt_benchmark_tb runs both divergent (PC 0x04) and nested (PC 0x00) kernels in one run
python3 - << 'PYEOF'
from pathlib import Path
def merge_mem(files, sentinel):
    lines = []
    for f in files:
        for line in Path(f).read_text().splitlines():
            line = line.strip()
            if line and line.lower() != sentinel and line not in lines:
                lines.append(line)
    lines.append(sentinel)
    return "\n".join(lines) + "\n"
Path("build/metadata/simt_branch_metadata.mem").write_text(
    merge_mem(["build/metadata/bench_div_branch.mem", "build/metadata/bench_nest_branch.mem"], "ffffffffffffffff")
)
Path("build/metadata/simt_join_metadata.mem").write_text(
    merge_mem(["build/metadata/bench_div_join.mem", "build/metadata/bench_nest_join.mem"], "ffffffffffffffffffffffff")
)
PYEOF
if iverilog -g2012 -s simt_benchmark_tb -o "$LOG_DIR/INT_simt_benchmark_tb.out" "${COMMON_SOURCES[@]}" testbench/integration/simt_benchmark_tb.v >"$LOG_DIR/INT_simt_benchmark_tb_compile.log" 2>&1 \
   && vvp "$LOG_DIR/INT_simt_benchmark_tb.out" >"$LOG_DIR/INT_simt_benchmark_tb_simulation.log" 2>&1; then
    pass "INT_simt_benchmark_tb"
else
    fail "INT_simt_benchmark_tb"
fi


# ============================================================
# FINAL SUMMARY
# ============================================================

echo
echo "============================================================"
echo "                 REGRESSION SUMMARY"
echo "============================================================"

echo "Passed: $PASS_COUNT"
echo "Failed: $FAIL_COUNT"
echo
echo "Logs are available in:"
echo "$LOG_DIR"

if [[ "$FAIL_COUNT" -eq 0 ]]; then
    echo
    echo "ALL SIMT REGRESSION TESTS PASSED"
    exit 0
else
    echo
    echo "SIMT REGRESSION FAILED"
    exit 1
fi
