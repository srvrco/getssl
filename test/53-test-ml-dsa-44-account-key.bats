#! /usr/bin/env bats

load '/bats-support/load.bash'
load '/bats-assert/load.bash'
load '/getssl/test/test_helper.bash'

setup() {
    export CURL_CA_BUNDLE=/root/pebble-ca-bundle.crt
}

teardown_file() {
    cleanup_environment
}

@test "Create and renew a certificate using an ML-DSA-44 account key" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    if ! openssl genpkey -algorithm ML-DSA-44 -out /dev/null 2>/dev/null; then
        skip "OpenSSL does not support ML-DSA-44"
    fi

    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-http01-no-ari.cfg"
    setup_environment
    init_getssl
    cat <<- 'EOF_CONFIG' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
ACCOUNT_KEY_TYPE="ML-DSA-44"
EOF_CONFIG

    create_certificate
    assert_success
    check_output_for_errors
    check_certificates

    # Check the account key uses the correct algorithim
    run openssl pkey -in "${INSTALL_DIR}/.getssl/account.key" -noout -text
    assert_success
    assert_output --partial "ML-DSA-44"

    # Force a renewal to check that code path
    run "${CODE_DIR}/getssl" -U -d -f "$GETSSL_HOST"
    assert_success
    check_output_for_errors

    # Check the renewed certificate uses the default domain key algorithm
    run openssl x509 -in "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt" -noout -text
    assert_success
    assert_output --partial "secp384r1"
}

@test "Create and renew a certificate when account and private keys both use ML-DSA-44" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    if ! openssl genpkey -algorithm ML-DSA-44 -out /dev/null 2>/dev/null; then
        skip "OpenSSL does not support ML-DSA-44"
    fi

    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-http01-no-ari.cfg"
    setup_environment
    init_getssl
    cat <<- 'EOF_CONFIG' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
ACCOUNT_KEY_TYPE="ML-DSA-44"
PRIVATE_KEY_ALG="ML-DSA-44"
EOF_CONFIG

    create_certificate
    assert_success
    check_output_for_errors
    check_certificates

    # Check the account key uses the correct algorithm
    run openssl pkey -in "${INSTALL_DIR}/.getssl/account.key" -noout -text
    assert_success
    assert_output --partial "ML-DSA-44"

    # Check the key uses the correct algorithm
    run openssl pkey -in "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key" -noout -text
    assert_success
    assert_output --partial "ML-DSA-44"

    # Check the certificate uses the correct algorithm
    run openssl x509 -in "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt" -noout -text
    assert_success
    assert_output --partial "ML-DSA-44"

    # Force a renewal to check that code path
    run "${CODE_DIR}/getssl" -U -d -f "$GETSSL_HOST"
    assert_success
    check_output_for_errors

    # Check the renewed certificate uses ML-DSA-44
    run openssl x509 -in "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt" -noout -text
    assert_success
    assert_output --partial "ML-DSA-44"
}

@test "Roll over an RSA account key to ML-DSA-44 without changing the account ID" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    if ! openssl genpkey -algorithm ML-DSA-44 -out /dev/null 2>/dev/null; then
        skip "OpenSSL does not support ML-DSA-44"
    fi

    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-http01-no-ari.cfg"
    setup_environment
    init_getssl
    create_certificate
    assert_success
    check_output_for_errors

    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_success
    account_id_before=$(echo "$output" | sed -n 's/^Account Id is: //p')
    cat <<- 'EOF_CONFIG' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
ACCOUNT_KEY_TYPE="ML-DSA-44"
EOF_CONFIG

    run "${CODE_DIR}/getssl" -U -d -f "$GETSSL_HOST"
    assert_success
    assert_line --partial "ACME keyChange succeeded; account ID ${account_id_before} preserved"
    check_output_for_errors

    run openssl pkey -in "${INSTALL_DIR}/.getssl/account.key" -noout -text
    assert_success
    assert_output --partial "ML-DSA-44"

    run "${CODE_DIR}/getssl" --account-id "${GETSSL_HOST}"
    assert_success
    account_id_after=$(echo "$output" | sed -n 's/^Account Id is: //p')
    assert_equal "$account_id_after" "$account_id_before"
}
