package database_test

import (
	"context"
	"net"
	"testing"
	"time"

	"onboarding-service/internal/database"
	"onboarding-service/internal/database/databasetest"
	"onboarding-service/internal/models"

	"github.com/stretchr/testify/require"
)

func TestOpenFailsWhenPostgresIsUnreachable(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, err := database.Open(ctx, "postgres://nobody:x@127.0.0.1:1/none?sslmode=disable")
	require.Error(t, err)
}

// A server that accepts the connection but never answers must not hang the start.
func TestOpenStopsAtTheTimeout(t *testing.T) {
	silent, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	defer silent.Close()

	ctx, cancel := context.WithTimeout(context.Background(), 200*time.Millisecond)
	defer cancel()
	result := make(chan error, 1)
	go func() {
		_, err := database.Open(ctx, "postgres://nobody:x@"+silent.Addr().String()+"/none?sslmode=disable")
		result <- err
	}()
	select {
	case err := <-result:
		require.ErrorIs(t, err, context.DeadlineExceeded)
	case <-time.After(5 * time.Second):
		t.Fatal("Open ignored the context's timeout")
	}
}

func TestMigrateKeepsExistingRows(t *testing.T) {
	db := databasetest.Open(t)
	record := models.OnboardingRecord{FirstName: "Åsa", LastName: "Test", PersonalEmail: "asa@example.com", AssignedTeam: "IT"}
	require.NoError(t, db.Create(&record).Error)

	require.NoError(t, database.Migrate(db))

	var got models.OnboardingRecord
	require.NoError(t, db.First(&got, record.ID).Error)
	require.Equal(t, "Åsa", got.FirstName)
	require.Equal(t, models.StateNotified, got.State)
}
