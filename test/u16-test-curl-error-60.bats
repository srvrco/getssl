#! /usr/bin/env bats

load '/bats-support/load.bash'
load '/bats-assert/load.bash'
load '/getssl/test/test_helper.bash'


# Unit tests for the error check_getssl_upgrade() gives when curl exits with 60
# (the server's certificate could not be verified).  The usual cause is out of
# date CA certificates, so the message must say so rather than only blaming
# curl's SNI support.  curl is replaced by a function, so these tests make no
# network requests.

setup() {
    [ ! -f "$BATS_RUN_TMPDIR/failed.skip" ] || skip "skipping tests after first failure"

    . /getssl/getssl --source

    # check_getssl_upgrade() creates a temporary file when it gets as far as downloading the release
    export TMPDIR="$BATS_TEST_TMPDIR"
    CURL_CALLS="$BATS_TEST_TMPDIR/curl_calls"
    export CURL_CALLS
    echo 0 > "$CURL_CALLS"
}


teardown() {
    [ -n "$BATS_TEST_COMPLETED" ] || touch "$BATS_RUN_TMPDIR/failed.skip"
}


@test "check_getssl_upgrade explains a curl certificate verification failure when checking for releases" {
    curl() { return 60; }

    run check_getssl_upgrade

    assert_failure
    assert_output --partial "curl error 60"
    assert_output --partial "SSL certificate could not be verified"
    assert_output --partial "CA certificates"
    assert_output --partial "SNI"
    refute_output --partial "curl needs updating"
}


@test "check_getssl_upgrade explains a curl certificate verification failure when downloading the release" {
    # The first call (the release check) succeeds, the second (the download) fails with 60
    curl() {
        local calls
        calls=$(<"$CURL_CALLS")
        echo $(( calls + 1 )) > "$CURL_CALLS"
        if [ "$calls" -eq 0 ]; then
            echo '{"tag_name":"v99.0.0","body":"test release"}'
            return 0
        fi
        return 60
    }
    _UPGRADE=1

    run check_getssl_upgrade

    assert_failure
    assert_output --partial "curl error 60"
    assert_output --partial "SSL certificate could not be verified"
    assert_output --partial "CA certificates"
    assert_output --partial "SNI"
    refute_output --partial "curl needs updating"
    # Make sure the failure came from the download and not from the release check
    [ "$(<"$CURL_CALLS")" -eq 2 ]
}


@test "check_getssl_upgrade still reports other curl errors by their exit code" {
    curl() { return 6; }

    run check_getssl_upgrade

    assert_failure
    assert_output --partial "curl error checking releases: 6"
}
