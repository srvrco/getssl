#! /usr/bin/env bats

load '/bats-support/load.bash'
load '/bats-assert/load.bash'
load '/getssl/test/test_helper.bash'


key_curve() {
    openssl ec -in "$1" -noout -text 2>/dev/null \
        | awk '/ASN1 OID:/ { print $3; exit }'
}

certificate_curve() {
    openssl x509 -in "$1" -noout -text 2>/dev/null \
        | awk '/ASN1 OID:/ { print $3; exit }'
}

assert_certificate_curve() {
    local expected_curve="$1"
    local domain_dir="${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}"
    assert_equal "$(key_curve "${domain_dir}/${GETSSL_CMD_HOST}.key")" "$expected_curve"
    assert_equal "$(certificate_curve "${domain_dir}/${GETSSL_CMD_HOST}.crt")" "$expected_curve"
}

setup() {
    [ ! -f "$BATS_RUN_TMPDIR/failed.skip" ] || skip "skipping tests after first failure"
}


teardown() {
    [ -n "$BATS_TEST_COMPLETED" ] || touch "$BATS_RUN_TMPDIR/failed.skip"
}


@test "Create new certificate using staging server and prime256v1" {
    if [ -z "$STAGING" ]; then
        skip "Running local tests this is a staging server test"
    fi
    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-dns01.cfg"

    setup_environment
    init_getssl
    cat <<- EOF > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
PRIVATE_KEY_ALG=prime256v1
UPGRADE_PRIME256V1="false"
EOF
    create_certificate
    assert_success
    check_output_for_errors
    assert_certificate_curve "prime256v1"
}


@test "Force renewal of certificate using staging server and prime256v1" {
    if [ -z "$STAGING" ]; then
        skip "Running local tests this is a staging server test"
    fi
    run "${CODE_DIR}/getssl" -U -d -f "$GETSSL_HOST"
    assert_success
    check_output_for_errors
    assert_certificate_curve "prime256v1"
    cleanup_environment
}


@test "Create new certificate using staging server and secp384r1" {
    if [ -z "$STAGING" ]; then
        skip "Running local tests this is a staging server test"
    fi
    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-dns01.cfg"

    setup_environment
    init_getssl
    cat <<- EOF > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
PRIVATE_KEY_ALG=secp384r1
EOF
    create_certificate
    assert_success
    check_output_for_errors
    assert_certificate_curve "secp384r1"
}


@test "Force renewal of certificate using staging server and secp384r1" {
    if [ -z "$STAGING" ]; then
        skip "Running local tests this is a staging server test"
    fi
    run "${CODE_DIR}/getssl" -U -d -f "$GETSSL_HOST"
    assert_success
    check_output_for_errors
    assert_certificate_curve "secp384r1"
    cleanup_environment
}


# Note letsencrypt doesn't support ECDSA curve P-521 as it's being deprecated
