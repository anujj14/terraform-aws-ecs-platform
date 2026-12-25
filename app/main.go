package main

import (
	"context"
	"crypto/rand"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed index.html
var indexHTML []byte

type dbCredentials struct {
	Username string `json:"username"`
	Password string `json:"password"`
	Host     string `json:"host"`
	Port     uint16 `json:"port"`
	DBName   string `json:"dbname"`
}

type createPasteRequest struct {
	Content       string `json:"content"`
	BurnAfterRead *bool  `json:"burn_after_read"`
}

type server struct {
	db  *pgxpool.Pool
	log *slog.Logger
}

func loadDBConfig() (*pgxpool.Config, error) {
	raw := os.Getenv("DB_CREDENTIALS")
	if raw == "" {
		return nil, errors.New("DB_CREDENTIALS environment variable is not set")
	}

	var creds dbCredentials
	if err := json.Unmarshal([]byte(raw), &creds); err != nil {
		return nil, fmt.Errorf("parse DB_CREDENTIALS: %w", err)
	}

	sslMode := os.Getenv("DB_SSLMODE")
	if sslMode == "" {
		sslMode = "require"
	}

	u := &url.URL{
		Scheme: "postgres",
		User:   url.UserPassword(creds.Username, creds.Password),
		Host:   net.JoinHostPort(creds.Host, strconv.Itoa(int(creds.Port))),
		Path:   creds.DBName,
	}
	q := u.Query()
	q.Set("sslmode", sslMode)
	u.RawQuery = q.Encode()

	return pgxpool.ParseConfig(u.String())
}

func initSchema(ctx context.Context, db *pgxpool.Pool) error {
	_, err := db.Exec(ctx, `
		CREATE TABLE IF NOT EXISTS pastes (
			id TEXT PRIMARY KEY,
			content TEXT NOT NULL,
			burn_after_read BOOLEAN NOT NULL DEFAULT TRUE,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		)
	`)
	return err
}

func newID() (string, error) {
	b := make([]byte, 8)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return hex.EncodeToString(b), nil
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()

	if err := s.db.Ping(ctx); err != nil {
		s.log.Error("health check failed", "error", err)
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "unhealthy"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) handleCreatePaste(w http.ResponseWriter, r *http.Request) {
	var req createPasteRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20)).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid json"})
		return
	}
	if req.Content == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "content is required"})
		return
	}

	burn := true
	if req.BurnAfterRead != nil {
		burn = *req.BurnAfterRead
	}

	id, err := newID()
	if err != nil {
		s.log.Error("generate id failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "internal error"})
		return
	}

	_, err = s.db.Exec(
		r.Context(),
		"INSERT INTO pastes (id, content, burn_after_read) VALUES ($1, $2, $3)",
		id, req.Content, burn,
	)
	if err != nil {
		s.log.Error("insert paste failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "internal error"})
		return
	}

	s.log.Info("paste created", "id", id, "burn_after_read", burn)
	writeJSON(w, http.StatusCreated, map[string]any{
		"id":              id,
		"burn_after_read": burn,
	})
}

func (s *server) handleGetPaste(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		s.log.Error("begin tx failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "internal error"})
		return
	}
	defer tx.Rollback(r.Context())

	var content string
	var burn bool
	var createdAt time.Time

	err = tx.QueryRow(
		r.Context(),
		"SELECT content, burn_after_read, created_at FROM pastes WHERE id = $1 FOR UPDATE",
		id,
	).Scan(&content, &burn, &createdAt)
	if errors.Is(err, pgx.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "paste not found"})
		return
	}
	if err != nil {
		s.log.Error("query paste failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "internal error"})
		return
	}

	if burn {
		if _, err := tx.Exec(r.Context(), "DELETE FROM pastes WHERE id = $1", id); err != nil {
			s.log.Error("delete paste failed", "error", err)
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "internal error"})
			return
		}
	}

	if err := tx.Commit(r.Context()); err != nil {
		s.log.Error("commit tx failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "internal error"})
		return
	}

	s.log.Info("paste read", "id", id, "burned", burn)
	writeJSON(w, http.StatusOK, map[string]any{
		"id":         id,
		"content":    content,
		"burned":     burn,
		"created_at": createdAt,
	})
}

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	dbCfg, err := loadDBConfig()
	if err != nil {
		logger.Error("database config error", "error", err)
		os.Exit(1)
	}

	pool, err := pgxpool.NewWithConfig(ctx, dbCfg)
	if err != nil {
		logger.Error("database pool error", "error", err)
		os.Exit(1)
	}
	defer pool.Close()

	var initErr error
	for attempt := 1; attempt <= 10; attempt++ {
		initErr = initSchema(ctx, pool)
		if initErr == nil {
			break
		}
		logger.Warn("waiting for database", "attempt", attempt, "error", initErr)
		select {
		case <-ctx.Done():
			os.Exit(1)
		case <-time.After(2 * time.Second):
		}
	}
	if initErr != nil {
		logger.Error("schema init error", "error", initErr)
		os.Exit(1)
	}

	srv := &server{db: pool, log: logger}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", srv.handleHealth)
	mux.HandleFunc("POST /pastes", srv.handleCreatePaste)
	mux.HandleFunc("GET /pastes/{id}", srv.handleGetPaste)
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("Referrer-Policy", "no-referrer")
		_, _ = w.Write(indexHTML)
	})

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      10 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	go func() {
		logger.Info("server listening", "port", port)
		if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Error("server error", "error", err)
			os.Exit(1)
		}
	}()

	<-ctx.Done()
	logger.Info("shutting down")

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = httpServer.Shutdown(shutdownCtx)
}
