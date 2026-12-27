// Package databasetest gives each test its own Postgres database. The user in
// TEST_DATABASE_URL must be allowed to create databases. See Development in README.md.
package databasetest

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"net/url"
	"os"
	"testing"

	"onboarding-service/internal/database"

	"github.com/stretchr/testify/require"
	"gorm.io/gorm"
)

// Open creates a database with the service's tables, and drops it when the test ends. Without
// TEST_DATABASE_URL it skips the test, but in CI it fails it, because a skip there would hide untested code.
func Open(t *testing.T) *gorm.DB {
	t.Helper()
	adminURL := os.Getenv("TEST_DATABASE_URL")
	if adminURL == "" {
		if os.Getenv("CI") != "" {
			t.Fatal("TEST_DATABASE_URL must be set in CI")
		}
		t.Skip("TEST_DATABASE_URL is not set: see README.md, Development")
	}

	// Cleanups run last-registered first: close the test database, drop it, close the admin connection.
	admin := connect(t, adminURL)
	suffix := make([]byte, 6)
	_, _ = rand.Read(suffix)
	name := "test_" + hex.EncodeToString(suffix)
	require.NoError(t, admin.Exec("CREATE DATABASE "+name).Error)
	t.Cleanup(func() {
		if err := admin.Exec("DROP DATABASE " + name + " WITH (FORCE)").Error; err != nil {
			t.Errorf("dropping test database %s: %v", name, err)
		}
	})

	u, err := url.Parse(adminURL)
	require.NoError(t, err)
	u.Path = "/" + name
	db := connect(t, u.String())
	require.NoError(t, database.Migrate(db))
	return db
}

func connect(t *testing.T, url string) *gorm.DB {
	t.Helper()
	db, err := database.Open(context.Background(), url)
	require.NoError(t, err)
	t.Cleanup(func() {
		if sqlDB, err := db.DB(); err == nil {
			_ = sqlDB.Close()
		}
	})
	return db
}
