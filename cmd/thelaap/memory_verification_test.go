package main

import (
	"encoding/json"
	"strings"
	"testing"
	"time"

	"thelaap/internal/budget"
)

func TestStoppedProgramsHaveAnEmptyMeasuredProcessList(t *testing.T) {
	withConfig(t, Config{})
	withPiFile(t, `{"providers":{}}`)
	processes, warnings := runtimeFootprints(nil)
	if len(warnings) != 0 || len(processes) != 0 {
		t.Fatalf("unexpected measurements: %v, %v", processes, warnings)
	}
	data, err := json.Marshal(MemState{Processi: processes})
	if err != nil || !strings.Contains(string(data), `"processi":[]`) {
		t.Fatalf("completed empty collection must be [], never unknown/null: %s, %v", data, err)
	}
}

func TestTrayModelAvailabilityUsesAdmissionBudgetNotIdlePages(t *testing.T) {
	m := MemState{TotaleGB: 128, LiberaGB: 1, Processi: []budget.RuntimeUsage{}}
	p := budget.Policy{MinFreeBytes: 16e9}
	got := modelAvailabilityGB(m, 60e9, 24, p)
	if got == nil || *got != 44 {
		t.Fatalf("available=%v, want 44 GB after the admission margin, even with 1 GB of idle pages", got)
	}
	if got := modelAvailabilityGB(m, 0, 24, p); got != nil {
		t.Fatalf("unknown or exhausted system budget must not promise available memory: %v", *got)
	}
	m.MisureIncomplete = true
	if got := modelAvailabilityGB(m, 60e9, 24, p); got != nil {
		t.Fatal("incomplete measurements must not promise available memory")
	}
}

func TestModelActionsRequireVerifiedMemorySnapshot(t *testing.T) {
	for _, tt := range []struct {
		name   string
		memory MemState
		want   bool
	}{
		{"not collected", MemState{}, false},
		{"fresh", MemState{Istante: time.Now(), TotaleGB: 128}, true},
		{"stale", MemState{Istante: time.Now().Add(-time.Minute), TotaleGB: 128}, false},
		{"missing runtime measurement", MemState{Istante: time.Now(), TotaleGB: 128, MisureIncomplete: true}, false},
	} {
		t.Run(tt.name, func(t *testing.T) {
			if got := modelSnapshotVerified(tt.memory); got != tt.want {
				t.Fatalf("verified=%v, want %v", got, tt.want)
			}
		})
	}
}

func TestLoadedHTTPDoesNotConfuseMissingWithEmpty(t *testing.T) {
	for _, tt := range []struct {
		name, status, health string
		verified             bool
	}{
		{"no response", "", "", false},
		{"health alone", "", `{"status":"ok"}`, false},
		{"malformed response", `not JSON`, "", false},
		{"empty model list", `{"models":[]}`, "", true},
		{"unrecognized model records", `{"models":[{}]}`, "", false},
		{"explicit unloaded model", `{"models":[{"id":"test","loaded":false}]}`, "", true},
		{"explicit empty pool", "", `{"engine_pool":{"loaded_count":0}}`, true},
		{"positive count without model information", "", `{"engine_pool":{"loaded_count":1}}`, false},
		{"positive count with measured model", "", `{"engine_pool":{"loaded_count":1,"current_model_memory":2000000000}}`, true},
		{"resident model", "", `{"model":"actual-model"}`, true},
	} {
		t.Run(tt.name, func(t *testing.T) {
			if got := loadedHTTPVerified([]byte(tt.status), []byte(tt.health)); got != tt.verified {
				t.Fatalf("verification=%v, want %v", got, tt.verified)
			}
		})
	}
}
