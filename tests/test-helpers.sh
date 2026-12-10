#!/usr/bin/env bash
# Test suite for omarchy-airplay-mirror helpers.
# Runs without installing anything and without requiring uxplay or systemd.
# Tests parse logic, validation, config file handling, and argument generation.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
readonly ROOT="$PWD"

passed=0
failed=0

pass() { 
  echo "  PASS $1"
  passed=$((passed + 1))
}

fail() { 
  echo "  FAIL $1"
  failed=$((failed + 1))
}

test_section() {
  echo
  echo "Testing: $1"
}

# Test ctl helper without actually running systemctl
test_ctl_validation() {
  test_section "ctl validation"
  
  local ctl="$ROOT/bin/omarchy-airplay-mirror-ctl"
  
  # Test that help works
  if "$ctl" --help >/dev/null 2>&1; then
    pass "ctl --help works"
  else
    fail "ctl --help failed"
  fi
  
  # Test config with defaults (this loads and validates defaults)
  if output=$("$ctl" config 2>&1); then
    if echo "$output" | grep -q "NAME="; then
      pass "ctl config returns config format"
    else
      fail "ctl config output format wrong"
    fi
  else
    fail "ctl config failed"
  fi
  
  # Test uxplay-args generation
  if output=$("$ctl" uxplay-args 2>&1); then
    if echo "$output" | grep -q "^-p$"; then
      pass "ctl uxplay-args includes -p flag"
    else
      fail "ctl uxplay-args missing -p flag"
    fi
    if echo "$output" | grep -q "^7100$"; then
      pass "ctl uxplay-args includes default port"
    else
      fail "ctl uxplay-args missing default port"
    fi
    if echo "$output" | grep -q "^-vs$"; then
      pass "ctl uxplay-args includes video sink flag"
    else
      fail "ctl uxplay-args missing video sink flag"
    fi
  else
    fail "ctl uxplay-args failed"
  fi
}

test_ctl_config_parsing() {
  test_section "ctl config file parsing"
  
  local ctl="$ROOT/bin/omarchy-airplay-mirror-ctl"
  local tmpdir=$(mktemp -d)
  
  export XDG_CONFIG_HOME="$tmpdir"
  mkdir -p "$tmpdir/omarchy-airplay-mirror"
  local config="$tmpdir/omarchy-airplay-mirror/receiver.conf"
  
  # Create a test config
  cat > "$config" <<EOF
NAME=Test Receiver
PORT=7200
AUTO_OFF=120
VIDEO_SINK=glimagesink
FULLSCREEN=1
DECODER=vah264dec
AUDIO_SINK=autoaudiosink
EOF
  
  # Test that config is loaded
  if output=$("$ctl" uxplay-args 2>&1); then
    # The output has one arg per line, check for the values
    if echo "$output" | grep -A1 "^-n$" | grep -q "^Test Receiver$"; then
      pass "ctl loads custom receiver name"
    else
      fail "ctl did not load custom receiver name"
    fi
    if echo "$output" | grep -A1 "^-p$" | grep -q "^7200$"; then
      pass "ctl loads custom port"
    else
      fail "ctl did not load custom port"
    fi
    if echo "$output" | grep -A1 "^-vd$" | grep -q "^vah264dec$"; then
      pass "ctl loads custom decoder"
    else
      fail "ctl did not load custom decoder"
    fi
  else
    fail "ctl uxplay-args failed with custom config"
  fi
  
  unset XDG_CONFIG_HOME
  rm -rf "$tmpdir"
}

test_firewall_validation() {
  test_section "firewall helper validation"
  
  local fw="$ROOT/bin/omarchy-airplay-mirror-firewall"
  
  # Test that help works (capture output to avoid pipefail issues)
  local help_output=$("$fw" 2>&1 || true)
  if echo "$help_output" | grep -q "Usage:"; then
    pass "firewall helper shows usage"
  else
    fail "firewall helper usage missing"
  fi
  
  # Test dry run with valid IP
  export DRY_RUN=1
  if output=$("$fw" allow 192.168.1.20 2>&1); then
    if echo "$output" | grep -q "would run:.*pkexec.*ufw"; then
      pass "firewall allow dry run produces ufw commands"
    else
      fail "firewall allow dry run format wrong"
    fi
    if echo "$output" | grep -q "7100:7102"; then
      pass "firewall uses correct port range"
    else
      fail "firewall port range wrong"
    fi
    if echo "$output" | grep -q "5353"; then
      pass "firewall includes mDNS port"
    else
      fail "firewall missing mDNS port"
    fi
  else
    fail "firewall allow dry run failed"
  fi
  
  # Test revoke dry run
  if output=$("$fw" revoke 192.168.1.20 2>&1); then
    if echo "$output" | grep -q "would run:.*pkexec.*ufw.*delete"; then
      pass "firewall revoke dry run includes delete"
    else
      fail "firewall revoke dry run format wrong"
    fi
  else
    fail "firewall revoke dry run failed"
  fi
  
  unset DRY_RUN
}

test_deps_checker() {
  test_section "deps checker"
  
  local deps="$ROOT/bin/omarchy-airplay-mirror-deps"
  
  # This will fail because we don't have uxplay, but it should run
  if output=$("$deps" 2>&1); then
    # If all deps are present (unlikely in CI), that's fine
    if echo "$output" | grep -q "All required dependencies found"; then
      pass "deps checker found all deps (unexpected but ok)"
    else
      fail "deps checker succeeded but gave wrong output"
    fi
  else
    # Expected to fail in CI
    if echo "$output" | grep -q "Required"; then
      pass "deps checker runs and checks dependencies"
    else
      fail "deps checker output format wrong"
    fi
  fi
  
  # Test that it lists uxplay (capture output to avoid pipefail issues)
  output=$("$deps" 2>&1 || true)
  if echo "$output" | grep -q "uxplay"; then
    pass "deps checker mentions uxplay"
  else
    fail "deps checker missing uxplay"
  fi
  
  # Test that it checks avahi-daemon
  if echo "$output" | grep -q "avahi"; then
    pass "deps checker mentions avahi"
  else
    fail "deps checker missing avahi"
  fi
}

test_manifest() {
  test_section "manifest validation"
  
  local manifest="$ROOT/manifest.json"
  
  if [ -f "$manifest" ]; then
    pass "manifest.json exists"
  else
    fail "manifest.json missing"
    return
  fi
  
  # Test JSON is valid
  if python3 -m json.tool "$manifest" >/dev/null 2>&1; then
    pass "manifest is valid JSON"
  else
    fail "manifest is not valid JSON"
  fi
  
  # Test required fields
  if grep -q '"id".*"io.github.ne0vo1d.omarchy-airplay-mirror"' "$manifest"; then
    pass "manifest has correct id"
  else
    fail "manifest id wrong or missing"
  fi
  
  if grep -q '"kinds".*\[' "$manifest" && grep -q '"service"' "$manifest" && grep -q '"bar-widget"' "$manifest"; then
    pass "manifest declares service and bar-widget kinds"
  else
    fail "manifest kinds wrong or missing"
  fi
  
  if grep -q '"barWidget"' "$manifest"; then
    pass "manifest has barWidget section"
  else
    fail "manifest missing barWidget section"
  fi
}

test_bin_executability() {
  test_section "bin/ script executability"
  
  for script in "$ROOT"/bin/*; do
    if [ -f "$script" ]; then
      basename=$(basename "$script")
      if [ -x "$script" ]; then
        pass "bin/$basename is executable"
      else
        fail "bin/$basename is not executable"
      fi
    fi
  done
}

# Run all tests
test_manifest
test_bin_executability
test_ctl_validation
test_ctl_config_parsing
test_firewall_validation
test_deps_checker

# Summary
echo
echo "========================================"
echo "Test Results"
echo "========================================"
echo "Passed: $passed"
echo "Failed: $failed"
echo

if [ $failed -eq 0 ]; then
  echo "All tests passed!"
  exit 0
else
  echo "Some tests failed."
  exit 1
fi
