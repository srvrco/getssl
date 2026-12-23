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
    export CURL_CA_BUNDLE=/root/pebble-ca-bundle.crt
}


@test "Create new certificate using HTTP-01 verification (any dns tool)" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    CONFIG_FILE="getssl-http01.cfg"
    setup_environment
    init_getssl
    create_certificate
    assert_success

    run ${CODE_DIR}/getssl --account-id ${GETSSL_HOST}
    assert_line --partial "Account Id is:"
    refute_line --partial "WARNING:"
    assert_success

    cp "${INSTALL_DIR}/.getssl/account.key" "${INSTALL_DIR}/.getssl/account.key.orig"
    cat <<- 'EOF' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
ACCOUNT_KEY_TYPE="secp384r1"
EOF

    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_line --partial "Account Id is:"
    assert_line --partial "WARNING:"
    assert_line --partial "account key ${INSTALL_DIR}/.getssl/account.key uses rsa, but ACCOUNT_KEY_TYPE is secp384r1"
    assert_line --partial "the account key will be changed using ACME keyChange when certificates are next created or renewed"
    assert_line --partial "the account ID will be preserved"
    assert_success
    assert_files_equal \
        "${INSTALL_DIR}/.getssl/account.key.orig" \
        "${INSTALL_DIR}/.getssl/account.key"
    assert_file_not_exist "${INSTALL_DIR}/.getssl/account.key.bak"
}

@test "Roll over the account key on renewal after ACCOUNT_KEY_TYPE changes" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_success
    account_id_before=$(echo "$output" | sed -n 's/^Account Id is: //p')

    run "${CODE_DIR}/getssl" -U -d -f "${GETSSL_HOST}"
    assert_success
    assert_line --partial "account key ${INSTALL_DIR}/.getssl/account.key uses rsa, rolling over to secp384r1 using ACME keyChange"
    assert_line --partial "account key ${INSTALL_DIR}/.getssl/account.key backed up to ${INSTALL_DIR}/.getssl/account.key.bak"
    assert_line --partial "ACME keyChange succeeded; account ID ${account_id_before} preserved"
    check_output_for_errors

    assert_files_equal \
        "${INSTALL_DIR}/.getssl/account.key.orig" \
        "${INSTALL_DIR}/.getssl/account.key.bak"
    assert_files_not_equal \
        "${INSTALL_DIR}/.getssl/account.key.orig" \
        "${INSTALL_DIR}/.getssl/account.key"

    run openssl ec -in "${INSTALL_DIR}/.getssl/account.key" -noout -text
    assert_success
    assert_output --partial "ASN1 OID: secp384r1"

    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_success
    account_id_after=$(echo "$output" | sed -n 's/^Account Id is: //p')
    assert_equal "$account_id_after" "$account_id_before"
}

@test "Roll over an EC account key to RSA without changing the account ID" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    account_key="${INSTALL_DIR}/.getssl/account.key"
    cp "$account_key" "${account_key}.ec.orig"
    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_success
    account_id_before=$(echo "$output" | sed -n 's/^Account Id is: //p')
    cat <<- 'EOF_CONFIG' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
ACCOUNT_KEY_TYPE="rsa"
EOF_CONFIG

    run "${CODE_DIR}/getssl" -U -d -f "${GETSSL_HOST}"
    assert_success
    assert_line --partial "account key ${account_key} uses secp384r1, rolling over to rsa using ACME keyChange"
    assert_line --partial "ACME keyChange succeeded; account ID ${account_id_before} preserved"
    check_output_for_errors
    assert_files_equal "${account_key}.ec.orig" "${account_key}.bak"
    assert_files_not_equal "${account_key}.ec.orig" "$account_key"

    run openssl rsa -in "$account_key" -noout -text
    assert_success
    assert_output --partial "Private-Key:"

    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_success
    account_id_after=$(echo "$output" | sed -n 's/^Account Id is: //p')
    assert_equal "$account_id_after" "$account_id_before"
}
