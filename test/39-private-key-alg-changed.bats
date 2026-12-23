#! /usr/bin/env bats

load '/bats-support/load.bash'
load '/bats-assert/load.bash'
load '/getssl/test/test_helper.bash'


# This is run for every test
teardown() {
    [ -n "$BATS_TEST_COMPLETED" ] || touch $BATS_RUN_TMPDIR/failed.skip
    if [ -e /getssl/test/mv ]; then
      rm /getssl/test/mv
    fi
}

setup() {
    [ ! -f $BATS_RUN_TMPDIR/failed.skip ] || skip "skipping tests after first failure"
    export CURL_CA_BUNDLE=/root/pebble-ca-bundle.crt
}

teardown_file() {
    cleanup_environment
}

@test "Create new certificate to create a private key" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    CONFIG_FILE="getssl-http01-no-ari.cfg"
    setup_environment
    init_getssl
    create_certificate
    assert_success
    check_output_for_errors
    # save a copy of the private key
    cp "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key" "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key.orig"
}

@test "Renew certificate (not force) and check nothing happens and key doesn't change" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi

    run ${CODE_DIR}/getssl -U -d $GETSSL_HOST
    assert_success
    assert_line --partial "certificate is valid for more than 30 days"
    check_output_for_errors

    assert_files_equal \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key.orig" \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key"
}

@test "Force renewal and check key hasn't changed" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    run ${CODE_DIR}/getssl -U -d -f $GETSSL_HOST
    assert_success
    check_output_for_errors

    assert_files_equal \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key.orig" \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key"
}

@test "Change key algorithm, force renewal, and check key has changed" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi

    cat <<- 'EOF' > ${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg
PRIVATE_KEY_ALG="rsa"
EOF

    run ${CODE_DIR}/getssl -U -d $GETSSL_HOST
    assert_success
    refute_line --partial "certificate is valid for more than 30 days"

    check_output_for_errors

    assert_files_not_equal \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key.orig" \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key"
}

@test "Fail renewal when the private key cannot be backed up" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi

    key_file="${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key"
    cp "$key_file" "${key_file}.before-backup-failure"
    cat <<- 'EOF_CONFIG' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
PRIVATE_KEY_ALG="secp384r1"
EOF_CONFIG

    cat <<- 'MOCK_MV' > /getssl/test/mv
#!/usr/bin/env bash
echo "simulated mv failure" >&2
exit 1
MOCK_MV
    chmod +x "/getssl/test/mv"

    run "${CODE_DIR}/getssl" -U -d -f "$GETSSL_HOST"
    assert_failure
    assert_line --partial "simulated mv failure"
    assert_line --partial "failed to back up private key ${key_file} to ${key_file}.bak"
    assert_files_equal \
        "${key_file}.before-backup-failure" \
        "$key_file"
}
