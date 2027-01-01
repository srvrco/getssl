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
    FROM="${BATS_TEST_TMPDIR}/domain.crt"
    echo "certificate" > "$FROM"
}


@test "Check that a failed davs upload is an error" {
    # nothing listens on port 1
    run copy_file_to_location "domain certificate" "$FROM" "davs:user:secret:127.0.0.1:1:/certs/domain.crt"
    assert_failure
    assert_line --partial "problem copying domain certificate to 127.0.0.1 using davs"
}


@test "Check that a davs upload rejected by the server is an error" {
    # like curl, which only returns an error for HTTP 401 when --fail is used
    curl() {
        [[ " $* " == *" --fail "* ]] && return 22
        return 0
    }

    run copy_file_to_location "domain certificate" "$FROM" "davs:user:secret:127.0.0.1:443:/certs/domain.crt"
    assert_failure
    assert_line --partial "problem copying domain certificate to 127.0.0.1 using davs"
}


@test "Check that a failed ftps upload is an error" {
    FTP_PORT=1
    run copy_file_to_location "domain certificate" "$FROM" "ftps:user:secret:127.0.0.1:/certs/domain.crt"
    assert_failure
    assert_line --partial "problem copying domain certificate to 127.0.0.1 using ftps"
}


@test "Check that a failed ftpes upload is an error" {
    FTP_PORT=1
    run copy_file_to_location "domain certificate" "$FROM" "ftpes:user:secret:127.0.0.1:/certs/domain.crt"
    assert_failure
    assert_line --partial "problem copying domain certificate to 127.0.0.1 using ftpes"
}


@test "Check that a failed sftp upload is an error" {
    # sftp only returns an error for a failed command in batch mode
    sshpass() {
        [[ " $* " == *" sftp -oBatchMode=no -b - "* ]] && return 1
        return 0
    }

    run copy_file_to_location "domain certificate" "$FROM" "sftp:user:secret:127.0.0.1:/certs/domain.crt"
    assert_failure
    assert_line --partial "problem copying domain certificate to 127.0.0.1 using sftp"
}


@test "Check that successful uploads are not an error" {
    curl() { return 0; }
    sshpass() { return 0; }

    run copy_file_to_location "domain certificate" "$FROM" \
        "davs:user:secret:127.0.0.1:443:/certs/domain.crt;ftps:user:secret:127.0.0.1:/certs/domain.crt;ftpes:user:secret:127.0.0.1:/certs/domain.crt;sftp:user:secret:127.0.0.1:/certs/domain.crt"
    assert_success
    refute_line --partial "problem copying"
}
