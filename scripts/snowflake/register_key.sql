-- =====================================================================
-- Register the service user's PUBLIC key (run after setup.sql)
-- =====================================================================
-- 1. On your Mac, print the public key as one line (see README.md step 2):
--      grep -v "PUBLIC KEY" ~/.snowflake/keys/thelook_rsa_key.pub | tr -d '\n' | pbcopy
--    That copies it to the clipboard. It is the PUBLIC half, safe to paste.
-- 2. Paste it between the quotes below and run both statements.
-- The private key (.p8) never leaves your Mac and is never pasted anywhere.
-- =====================================================================

use role securityadmin;

alter user thelook_svc set rsa_public_key = 'PASTE_PUBLIC_KEY_HERE';

-- RSA_PUBLIC_KEY_FP in the output must equal the fingerprint printed by:
--   openssl rsa -pubin -in ~/.snowflake/keys/thelook_rsa_key.pub -outform DER \
--     | openssl dgst -sha256 -binary | openssl enc -base64
-- (Snowflake shows it prefixed with "SHA256:")
desc user thelook_svc;

-- Key rotation later: set RSA_PUBLIC_KEY_2 to the new key, switch the
-- client to the new private key, then unset RSA_PUBLIC_KEY.
