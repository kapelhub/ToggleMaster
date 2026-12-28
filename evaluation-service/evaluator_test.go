package main

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestServiceRequestEscapesFlagName(t *testing.T) {
	var requestURI, authorization string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requestURI = r.RequestURI
		authorization = r.Header.Get("Authorization")
		fmt.Fprint(w, `{"name":"test","is_enabled":true}`)
	}))
	defer server.Close()

	t.Setenv("SERVICE_API_KEY", "test-key")
	app := &App{FlagServiceURL: server.URL, HttpClient: server.Client()}
	if _, err := app.fetchFlag("name?next=http://other.example/#fragment"); err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(requestURI, "/flags/name%3Fnext=") || strings.Contains(requestURI, "?") {
		t.Fatalf("flag name was not confined to the path: %q", requestURI)
	}
	if authorization != "Bearer test-key" {
		t.Fatalf("unexpected authorization header: %q", authorization)
	}
}

func TestServiceRequestDoesNotFollowRedirect(t *testing.T) {
	redirected := false
	destination := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		redirected = true
	}))
	defer destination.Close()
	source := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, destination.URL, http.StatusFound)
	}))
	defer source.Close()

	app := &App{FlagServiceURL: source.URL, HttpClient: source.Client()}
	if _, err := app.fetchFlag("flag"); err == nil {
		t.Fatal("expected an error for a redirect")
	}
	if redirected {
		t.Fatal("request followed a redirect")
	}
}

func TestServiceRequestRejectsInvalidBaseURL(t *testing.T) {
	app := &App{HttpClient: http.DefaultClient}
	for _, base := range []string{"file:///tmp", "http://user:pass@example.com", "http://example.com?next=1"} {
		t.Run(base, func(t *testing.T) {
			if _, err := app.getServiceResponse(base, "flags", "flag"); err == nil {
				t.Fatal("expected invalid service URL to be rejected")
			}
		})
	}
}
