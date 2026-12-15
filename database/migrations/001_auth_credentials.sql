-- Add password storage required by public account registration.
-- Run once against an existing RouteSync database; this does not drop user data.
USE routesync_db;

CREATE TABLE IF NOT EXISTS Auth_Credential (
    user_id       INT PRIMARY KEY,
    password_salt CHAR(32)  NOT NULL,
    password_hash CHAR(128) NOT NULL,
    changed_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_auth_credential_user
        FOREIGN KEY (user_id) REFERENCES `User`(user_id)
        ON DELETE CASCADE
);
