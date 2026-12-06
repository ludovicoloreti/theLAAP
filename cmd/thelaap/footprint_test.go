package main

// La misura su cui si decide e il PICCO, non il valore corrente.
//
// Stava in budget_test.go finche budget era nello stesso pacchetto. Footprint
// vive in footprint.go, che legge dal sistema operativo e resta qui: il test la
// segue, invece di tenere internal/budget legato a un tipo che non gli appartiene.

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestRuntimeMemoryIncludesWorkersAndGrandchildren(t *testing.T) {
	parents := map[int]int{10: 1, 11: 10, 12: 10, 13: 11, 99: 1}
	values := map[int]Footprint{
		10: {CorrenteByte: 16, PiccoByte: 20},
		11: {CorrenteByte: 95, PiccoByte: 269},
		12: {CorrenteByte: 65, PiccoByte: 196, Stimato: true},
		13: {CorrenteByte: 24, PiccoByte: 30},
		99: {CorrenteByte: 9000, PiccoByte: 9000},
	}
	got, err := measureProcessFamily(10, parents, func(pid int) (Footprint, error) {
		return values[pid], nil
	})
	if err != nil || got.CorrenteByte != 200 || got.PiccoByte != 515 || !got.Stimato {
		t.Fatalf("runtime must include its entire process family, never an unrelated process: %+v, %v", got, err)
	}
}

func TestRuntimeMemoryMarksPartialMeasurements(t *testing.T) {
	got, err := measureProcessFamily(10, map[int]int{11: 10}, func(pid int) (Footprint, error) {
		if pid == 11 {
			return Footprint{}, fmt.Errorf("worker disappeared")
		}
		return Footprint{CorrenteByte: 16, PiccoByte: 20}, nil
	})
	if err != nil || got.CorrenteByte != 16 || !got.Stimato {
		t.Fatalf("a partial process family must be marked as an estimate: %+v, %v", got, err)
	}
}

func TestRuntimeMemoryCannotBecomeZeroWhenMeasurementFails(t *testing.T) {
	_, err := measureProcessFamily(10, nil, func(pid int) (Footprint, error) {
		return Footprint{}, fmt.Errorf("permission denied")
	})
	if err == nil {
		t.Fatal("unreadable process must return an error, not a zero measurement")
	}
}

func TestMappedWeightsIncludedOnlyWhenDeclared(t *testing.T) {
	path := filepath.Join(t.TempDir(), "weights.gguf")
	if err := os.WriteFile(path, make([]byte, 100), 0600); err != nil {
		t.Fatal(err)
	}
	measured := Footprint{CorrenteByte: 20, PiccoByte: 30}
	if got := withMappedWeights(measured, nil); got != measured {
		t.Fatalf("ordinary runtime changed: %+v", got)
	}
	got := withMappedWeights(measured, []string{path})
	if got.CorrenteByte != 120 || got.PiccoByte != 130 || !got.Stimato {
		t.Fatalf("mapped weights missing: %+v", got)
	}
}

const GB = 1_000_000_000

func gb(n float64) uint64 { return uint64(n * GB) }

// Il picco conta, non il valore corrente: ammettere sulla base del corrente
// significa autorizzare un sovraccarico che si manifesta dopo.
func TestSiDecideSulPiccoNonSulCorrente(t *testing.T) {
	o := Footprint{CorrenteByte: gb(59), PiccoByte: gb(79)}
	if o.ExpectedWeightBytes() != gb(79) {
		t.Errorf("peso da prevedere = %.0f GB, volevo 79 (il picco)",
			float64(o.ExpectedWeightBytes())/GB)
	}
	// Se il picco non è noto vale il corrente, non zero.
	o2 := Footprint{CorrenteByte: gb(30)}
	if o2.ExpectedWeightBytes() != gb(30) {
		t.Errorf("senza picco dovrebbe valere il corrente, ho %.0f GB",
			float64(o2.ExpectedWeightBytes())/GB)
	}
}
