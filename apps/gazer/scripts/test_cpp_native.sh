#!/usr/bin/env bash
# Builds and runs the host C++ googletest suite for Gazer's native UVC helpers
# (uvc_format_negotiator.cpp and uvc_frame_decoder.cpp), then enforces >= 90%
# line coverage on each source file and overall.
#
# Uses clang++/llvm-cov when a host clang with Linux profile runtime is
# available, otherwise g++/gcov (--json-format). Fails loudly on any build,
# test, zero-denominator, or coverage-threshold failure.
set -euo pipefail

THRESHOLD="${GAZER_CPP_COV_THRESHOLD:-90}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
TESTS_SRC_DIR="${APP_DIR}/android/app/src/main/cpp/tests"

if [ ! -f "${TESTS_SRC_DIR}/CMakeLists.txt" ]; then
  echo "test_cpp_native: FAIL - missing ${TESTS_SRC_DIR}/CMakeLists.txt" >&2
  exit 1
fi

BUILD_DIR="$(mktemp -d /tmp/gazer-cpp-tests-XXXXXX)"
cleanup() {
  rm -rf "${BUILD_DIR}"
}
trap cleanup EXIT

# Detect whether host clang++ + llvm-profdata + llvm-cov support Linux profile runtime.
COVERAGE_MODE="gcov"
CC_BIN=""
CXX_BIN=""
LLVM_PROFDATA_BIN=""
LLVM_COV_BIN=""

if command -v clang++ >/dev/null 2>&1 \
   && command -v clang >/dev/null 2>&1 \
   && command -v llvm-profdata >/dev/null 2>&1 \
   && command -v llvm-cov >/dev/null 2>&1; then
  PROBE_CPP="${BUILD_DIR}/cov_probe.cpp"
  PROBE_BIN="${BUILD_DIR}/cov_probe"
  printf 'int main(){return 0;}\n' > "${PROBE_CPP}"
  if clang++ -fprofile-instr-generate -fcoverage-mapping "${PROBE_CPP}" -o "${PROBE_BIN}" >/dev/null 2>&1; then
    COVERAGE_MODE="llvm-cov"
    CC_BIN="$(command -v clang)"
    CXX_BIN="$(command -v clang++)"
    LLVM_PROFDATA_BIN="$(command -v llvm-profdata)"
    LLVM_COV_BIN="$(command -v llvm-cov)"
  fi
  rm -f "${PROBE_CPP}" "${PROBE_BIN}"
fi

if [ "${COVERAGE_MODE}" = "gcov" ]; then
  CC_BIN="$(command -v gcc)"
  CXX_BIN="$(command -v g++)"
  GCOV_BIN="$(command -v gcov)"
fi

CMAKE_BIN="$(command -v cmake)"
GENERATOR_ARGS=()
if command -v ninja >/dev/null 2>&1; then
  GENERATOR_ARGS=(-G Ninja)
elif [ -x "/home/penguin/Android/Sdk/cmake/3.22.1/bin/ninja" ]; then
  GENERATOR_ARGS=(-G Ninja "-DCMAKE_MAKE_PROGRAM=/home/penguin/Android/Sdk/cmake/3.22.1/bin/ninja")
fi

echo "test_cpp_native: configuring host C++ tests (mode=${COVERAGE_MODE}, cc=${CC_BIN}, cxx=${CXX_BIN})"
"${CMAKE_BIN}" -S "${TESTS_SRC_DIR}" -B "${BUILD_DIR}/build" \
  "${GENERATOR_ARGS[@]}" \
  "-DCMAKE_C_COMPILER=${CC_BIN}" \
  "-DCMAKE_CXX_COMPILER=${CXX_BIN}" \
  -DCMAKE_BUILD_TYPE=Debug \
  -DGAZER_ENABLE_COVERAGE=ON \
  "-DGAZER_COVERAGE_MODE=${COVERAGE_MODE}"

echo "test_cpp_native: building gazer_uvc_unit_tests"
"${CMAKE_BIN}" --build "${BUILD_DIR}/build" --target gazer_uvc_unit_tests -- -j"$(nproc)"

TEST_BIN="${BUILD_DIR}/build/gazer_uvc_unit_tests"
if [ ! -x "${TEST_BIN}" ]; then
  echo "test_cpp_native: FAIL - built test binary missing at ${TEST_BIN}" >&2
  exit 1
fi

GTEST_JSON="${BUILD_DIR}/gtest-results.json"
echo "test_cpp_native: running googletest suite"
if [ "${COVERAGE_MODE}" = "llvm-cov" ]; then
  LLVM_PROFILE_FILE="${BUILD_DIR}/gazer.profraw" "${TEST_BIN}" "--gtest_output=json:${GTEST_JSON}"
else
  "${TEST_BIN}" "--gtest_output=json:${GTEST_JSON}"
fi

# Assert non-zero tests executed and zero failures/disabled regressions.
python3 - "${GTEST_JSON}" <<'GTEST_CHECK'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as fh:
    report = json.load(fh)

total = int(report.get("tests", 0))
failures = int(report.get("failures", 0))
errors = int(report.get("errors", 0))
disabled = int(report.get("disabled", 0))
print(f"test_cpp_native: googletest summary: {total - failures - errors}/{total} passed (failures={failures}, errors={errors}, disabled={disabled})")
if total <= 0:
    sys.stderr.write("test_cpp_native: FAIL - 0 C++ tests executed\n")
    sys.exit(1)
if failures > 0 or errors > 0:
    sys.stderr.write(f"test_cpp_native: FAIL - {failures} failure(s), {errors} error(s)\n")
    sys.exit(1)
GTEST_CHECK

TARGET_FILES="uvc_format_negotiator.cpp uvc_frame_decoder.cpp"

if [ "${COVERAGE_MODE}" = "llvm-cov" ]; then
  "${LLVM_PROFDATA_BIN}" merge -sparse "${BUILD_DIR}/gazer.profraw" -o "${BUILD_DIR}/gazer.profdata"
  "${LLVM_COV_BIN}" export "${TEST_BIN}" -instr-profile="${BUILD_DIR}/gazer.profdata" > "${BUILD_DIR}/cov.json"
  python3 - "${BUILD_DIR}/cov.json" "${THRESHOLD}" ${TARGET_FILES} <<'LLVM_CHECK'
import json
import os
import sys

cov_path = sys.argv[1]
threshold = float(sys.argv[2])
expected = sys.argv[3:]

with open(cov_path, "r", encoding="utf-8") as fh:
    data = json.load(fh)

found = {}
for item in data.get("data", []):
    for f in item.get("files", []):
        base = os.path.basename(f["filename"])
        if base in expected:
            lines = f["summary"]["lines"]
            found[base] = (int(lines["covered"]), int(lines["count"]))

total_covered = 0
total_lines = 0
failed = False
for name in expected:
    if name not in found:
        sys.stderr.write(f"test_cpp_native: FAIL - {name} missing from llvm-cov report\n")
        failed = True
        continue
    cov, cnt = found[name]
    if cnt <= 0:
        sys.stderr.write(f"test_cpp_native: FAIL - {name} has 0 instrumented lines\n")
        failed = True
        continue
    pct = 100.0 * cov / cnt
    print(f"test_cpp_native: coverage {name}: {cov}/{cnt} lines ({pct:.2f}%)")
    if pct < threshold:
        sys.stderr.write(f"test_cpp_native: FAIL - {name} coverage {pct:.2f}% < {threshold:.2f}%\n")
        failed = True
    total_covered += cov
    total_lines += cnt

if total_lines <= 0:
    sys.stderr.write("test_cpp_native: FAIL - 0 total instrumented lines\n")
    sys.exit(1)

overall = 100.0 * total_covered / total_lines
print(f"test_cpp_native: overall C++ coverage: {total_covered}/{total_lines} lines ({overall:.2f}%, threshold >= {threshold:.2f}%)")
if failed or overall < threshold:
    sys.exit(1)
LLVM_CHECK
else
  # Collect gcov JSON coverage for the two target compilation units.
  GCDA_FILES=()
  for src_name in ${TARGET_FILES}; do
    match="$(find "${BUILD_DIR}/build" -name "${src_name}.gcda" | head -n 1 || true)"
    if [ -z "${match}" ]; then
      echo "test_cpp_native: FAIL - missing .gcda file for ${src_name}" >&2
      exit 1
    fi
    GCDA_FILES+=("${match}")
  done

  python3 - "${GCOV_BIN}" "${THRESHOLD}" "${GCDA_FILES[@]}" -- ${TARGET_FILES} <<'GCOV_CHECK'
import json
import os
import subprocess
import sys

gcov_bin = sys.argv[1]
threshold = float(sys.argv[2])
sep = sys.argv.index("--")
gcda_files = sys.argv[3:sep]
expected = sys.argv[sep + 1:]

found = {}
for gcda in gcda_files:
    proc = subprocess.run(
        [gcov_bin, "--stdout", "--json-format", gcda],
        check=True,
        capture_output=True,
        text=True,
    )
    payload = json.loads(proc.stdout)
    for f in payload.get("files", []):
        base = os.path.basename(f.get("file", ""))
        if base in expected:
            lines = f.get("lines", [])
            by_line = found.setdefault(base, {})
            for entry in lines:
                ln = int(entry["line_number"])
                cnt = int(entry["count"])
                by_line[ln] = max(by_line.get(ln, 0), cnt)

total_covered = 0
total_lines = 0
failed = False
for name in expected:
    by_line = found.get(name, {})
    cnt = len(by_line)
    cov = sum(1 for v in by_line.values() if v > 0)
    if cnt <= 0:
        sys.stderr.write(f"test_cpp_native: FAIL - {name} has 0 instrumented lines in gcov report\n")
        failed = True
        continue
    pct = 100.0 * cov / cnt
    print(f"test_cpp_native: coverage {name}: {cov}/{cnt} lines ({pct:.2f}%)")
    if pct < threshold:
        sys.stderr.write(f"test_cpp_native: FAIL - {name} coverage {pct:.2f}% < {threshold:.2f}%\n")
        failed = True
    total_covered += cov
    total_lines += cnt

if total_lines <= 0:
    sys.stderr.write("test_cpp_native: FAIL - 0 total instrumented lines\n")
    sys.exit(1)

overall = 100.0 * total_covered / total_lines
print(f"test_cpp_native: overall C++ coverage: {total_covered}/{total_lines} lines ({overall:.2f}%, threshold >= {threshold:.2f}%)")
if failed or overall < threshold:
    sys.exit(1)
GCOV_CHECK
fi

echo "test_cpp_native: PASS"
