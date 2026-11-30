#!/usr/bin/env bats

setup() {
  load '../test_helper/load'

  export SUPDIR="$BATS_TEST_TMPDIR/supervise"
  # qmail.sh sets -eu and a fixed SUP, so run a copy aimed at the sandbox
  sed "s|^SUP=.*|SUP=\"$SUPDIR\"|" "$BATS_TEST_DIRNAME/../../include/qmail.sh" \
    > "$BATS_TEST_TMPDIR/qmail.sh"
}

commands() { grep -v '^[[:space:]]*#' "$1" | grep -v '^[[:space:]]*$'; }

@test "the deliverabled run script ends in a plain exec, no pipe" {
  run sh -c ". '$BATS_TEST_TMPDIR/qmail.sh'; install_service_qmail_deliverabled"
  assert_success

  local _run="$SUPDIR/deliverabled/run"
  run grep -c '|' "$_run"
  assert_output "0"

  run commands "$_run"
  [ "$(head -n 1 "$_run")" = "#!/bin/sh" ]
  assert_line --regexp '^exec \$BIN/softlimit .* \$BIN/qmail-deliverabled -f 2>&1$'
  [ "$(commands "$_run" | tail -n 1)" = 'exec $BIN/softlimit -m $MAXRAM $BIN/qmail-deliverabled -f 2>&1' ]
}

@test "the vpopmaild run script ends in a plain exec, no pipe" {
  run sh -c ". '$BATS_TEST_TMPDIR/qmail.sh'; install_service_vpopmaild"
  assert_success

  local _run="$SUPDIR/vpopmaild/run"
  run grep -c '|' "$_run"
  assert_output "0"
  [ "$(commands "$_run" | tail -n 1)" = 'exec /usr/local/bin/tcpserver -HRD 0.0.0.0 89 /usr/local/vpopmail/bin/vpopmaild 2>&1' ]
}

@test "install_service_log_run with a tag logs to syslog under it" {
  run sh -c ". '$BATS_TEST_TMPDIR/qmail.sh'; mkdir -p '$SUPDIR/deliverabled/log'; install_service_log_run deliverabled qmd"
  assert_success

  run commands "$SUPDIR/deliverabled/log/run"
  assert_line "exec /usr/local/bin/setuidgid qmaill /usr/bin/logger -t qmd"
  refute_output --partial multilog
  [ -x "$SUPDIR/deliverabled/log/run" ]
}

@test "install_service_log_run without a tag still uses multilog" {
  run sh -c ". '$BATS_TEST_TMPDIR/qmail.sh'; mkdir -p '$SUPDIR/qmail-send/log'; install_service_log_run qmail-send"
  assert_success

  run commands "$SUPDIR/qmail-send/log/run"
  assert_line "exec /usr/local/bin/setuidgid qmaill /usr/local/bin/multilog ./main"
}

@test "install_supervision gives deliverabled and vpopmaild syslog log services" {
  run grep -E '^\s+install_service_log_run (deliverabled qmd|vpopmaild vpopmaild)$' \
    "$BATS_TEST_DIRNAME/../../include/qmail.sh"
  assert_success
  assert_line --partial "deliverabled qmd"
  assert_line --partial "vpopmaild vpopmaild"
}
