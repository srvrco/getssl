#! /usr/bin/env bats

load '/bats-support/load.bash'
load '/bats-assert/load.bash'
load '/getssl/test/test_helper.bash'


setup() {
    [ ! -f "$BATS_RUN_TMPDIR/failed.skip" ] || skip "skipping tests after first failure"
}


teardown() {
    [ -n "$BATS_TEST_COMPLETED" ] || touch "$BATS_RUN_TMPDIR/failed.skip"
}


setup_file() {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal ARI/Pebble test"
    fi
    export CURL_CA_BUNDLE=/root/pebble-ca-bundle.crt
}


@test "ARI renewal window in the future skips renewal" {
    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-http01.cfg"
    setup_environment
    init_getssl
    create_certificate
    assert_success
    check_output_for_errors

    CERT=${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt
    ORIGINAL_SERIAL=$(openssl x509 -in "$CERT" -noout -serial)

    configure_pebble_ari_window future "$CERT"
    run "${CODE_DIR}/getssl" -U -d "$GETSSL_CMD_HOST"

    assert_success
    assert_line --partial 'certificate has not yet reached ARI renewal window'
    assert_line --partial "Not within ARI renewal window"
    check_output_for_errors

    UPDATED_SERIAL=$(openssl x509 -in "$CERT" -noout -serial)
    [[ "$ORIGINAL_SERIAL" = "$UPDATED_SERIAL" ]]
}


@test "ARI renewal window already open renews certificate" {
    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-http01.cfg"
    setup_environment
    init_getssl
    create_certificate
    assert_success
    check_output_for_errors

    CERT=${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt
    ORIGINAL_SERIAL=$(openssl x509 -in "$CERT" -noout -serial)

    configure_pebble_ari_window open "$CERT"
    run "${CODE_DIR}/getssl" -U -d "$GETSSL_CMD_HOST"

    assert_success
    assert_line --partial "Within ARI renewal window, using ARI"
    check_output_for_errors

    UPDATED_SERIAL=$(openssl x509 -in "$CERT" -noout -serial)
    [[ "$ORIGINAL_SERIAL" != "$UPDATED_SERIAL" ]]
}


@test "ARI renewal preserves account identity when the account key changes" {
    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-http01.cfg"
    setup_environment
    init_getssl
    create_certificate
    assert_success
    check_output_for_errors

    CERT=${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt
    ACCOUNT_KEY=${INSTALL_DIR}/.getssl/account.key
    cp "$ACCOUNT_KEY" "${ACCOUNT_KEY}.orig"

    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_success
    account_id_before=$(echo "$output" | sed -n 's/^Account Id is: //p')

    configure_pebble_ari_window open "$CERT"
    cat <<- 'EOF_CONFIG' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
ACCOUNT_KEY_TYPE="secp384r1"
EOF_CONFIG

    run "${CODE_DIR}/getssl" -U -d "$GETSSL_HOST"
    assert_success
    assert_line --partial "Within ARI renewal window, using ARI"
    assert_line --partial "ACME keyChange succeeded; account ID ${account_id_before} preserved"
    assert_line --partial '"replaces":'
    check_output_for_errors

    assert_files_equal "$ACCOUNT_KEY.orig" "${ACCOUNT_KEY}.bak"
    assert_files_not_equal "$ACCOUNT_KEY.orig" "$ACCOUNT_KEY"

    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_success
    account_id_after=$(echo "$output" | sed -n 's/^Account Id is: //p')
    assert_equal "$account_id_after" "$account_id_before"
}
