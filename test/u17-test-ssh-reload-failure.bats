#! /usr/bin/env bats

load '/bats-support/load.bash'
load '/bats-assert/load.bash'
load '/getssl/test/test_helper.bash'


# This is run for every test
teardown() {
    [ -n "$BATS_TEST_COMPLETED" ] || touch $BATS_RUN_TMPDIR/failed.skip
}

setup() {
    [ ! -f $BATS_RUN_TMPDIR/failed.skip ] || skip "skipping tests after first failure"
    . /getssl/getssl --source
}


# run the remote command locally, like ssh return its exit status
ssh() {
    shift
    bash -c "$*"
}


@test "Check that all reload commands run after a failure" {
    RELOAD_CMD=("ssh:user@server5:exit 3" "false" "ssh:user@server6:echo second ssh command")
    run reload_service
    assert_failure
    assert_line --partial "error running: ssh:user@server5:exit 3"
    assert_line --partial "error running: false"
    assert_line "second ssh command"
}


@test "Check that a successful ssh reload command is not an error" {
    RELOAD_CMD=("ssh:user@server5:true" "echo second command")
    run reload_service
    assert_success
    assert_line "second command"
}
