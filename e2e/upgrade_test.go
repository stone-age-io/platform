//go:build e2e

package e2e

import (
	"archive/tar"
	"archive/zip"
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/nats-io/nats.go/jetstream"
	"github.com/slackhq/nebula"
	"github.com/slackhq/nebula/config"
	"github.com/slackhq/nebula/logging"
)

// upgradeFloor is the oldest release that upgrades to this one: the promise
// for all of 1.x in platform-docs (stability.md, upgrade-notes.md).
const upgradeFloor = "0.21.0"

// floorSums are the release's published checksums.
var floorSums = map[string]string{
	"darwin_amd64.tar.gz": "a8fe407104ac8b54246352c3bbbc37553899404fd1a992e34c443b9d7214c57a",
	"darwin_arm64.tar.gz": "10efdfc52fcb595d824ce5019f9ab78a20e00ad17720a68276b8f40d81d9aeb5",
	"linux_amd64.tar.gz":  "8c952c301dffe64c85d58b6d59bbed31e75b13fadc4ad0c1c67c79cd3239e7b4",
	"linux_arm64.tar.gz":  "69d3ba58f1e60557c39047c077103577eaadca068d0e3e1dfbe3041a2d11a801",
	"windows_amd64.zip":   "9d54a43d15a07b844b1bea26edf338bc6511808238a3c82681f062bc0225864f",
}

// changedByUpgrade lists the fields an upgrade from the floor may change or
// drop. Adding one is a decision: say it in the CHANGELOG, and drop nothing a
// client reads (stability.md).
var changedByUpgrade = []string{
	"nebula_networks.active", // dropped in v0.38.0: nothing acted on it
}

// An installation used on the floor release still works on this one, and has
// the schema and API rules of a fresh install.
func TestUpgradeFromTheFloor(t *testing.T) {
	fresh := platform
	t.Cleanup(func() { platform = fresh })

	work := t.TempDir()
	oldBin := floorBinary(t, work)
	ports, err := freePorts(4)
	if err != nil {
		t.Fatal(err)
	}
	serve := func(bin string, seed ...[]string) {
		t.Helper()
		p, err := servePlatform(bin, work, ports, seed...)
		if p != nil {
			t.Cleanup(p.stop) // a second stop does nothing
		}
		if err != nil {
			if p != nil {
				p.dumpLog()
			}
			t.Fatalf("%s: %v", filepath.Base(bin), err)
		}
		platform = p
	}

	// The demo data has a row in nearly every collection a migration can touch.
	serve(oldBin, []string{"demo-seed", "--confirm"})
	tn := newTenant(t)
	role := tn.role(t, []string{">"}, []string{">"})
	nats := map[string]any{"mode": "auto", "role_id": role}
	none := map[string]any{"mode": "none"}
	_, userCreds := tn.natsUser(t, role)
	liveCreds := thingCreds(t, tn.thing(t, map[string]any{"nats": nats, "nebula": none}))
	offThing := tn.thing(t, map[string]any{"nats": nats, "nebula": none})
	offCreds := thingCreds(t, offThing)
	suspended := newTenant(t)
	_, suspendedCreds := suspended.natsUser(t, suspended.role(t, []string{">"}, []string{">"}))

	var network record
	platform.mustRequest(t, 200, "POST", "/collections/nebula_networks/records", platform.SUToken, map[string]any{
		"name": uniq("net"), "cidr_range": "10.42.0.0/24", "ca_id": findByOrg(t, "nebula_ca", tn.OrgID)[0].ID,
		"organization": tn.OrgID, "active": true,
	}, &network)
	nebulaThing := func(ip string) (thing, host string) {
		thing = tn.thing(t, map[string]any{"nats": none, "nebula": map[string]any{"mode": "auto", "network_id": network.ID, "overlay_ip": ip}})
		var th struct {
			NebulaHost string `json:"nebula_host"`
		}
		platform.mustRequest(t, 200, "GET", "/collections/things/records/"+thing, platform.SUToken, nil, &th)
		return thing, th.NebulaHost
	}
	_, peerHost := nebulaThing("10.42.0.10")
	revoked, _ := nebulaThing("10.42.0.11")

	js, err := jetstream.New(connect(t, userCreds))
	if err != nil {
		t.Fatal(err)
	}
	kv, err := js.CreateKeyValue(t.Context(), jetstream.KeyValueConfig{Bucket: "twin"})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := kv.PutString(t.Context(), "thing.X.setpoint", "21"); err != nil {
		t.Fatal(err)
	}

	// Both connect before they are switched off, so the refusals below mean something.
	connect(t, offCreds).Close()
	connect(t, suspendedCreds).Close()
	for _, thing := range []string{offThing, revoked} {
		platform.mustRequest(t, 200, "PATCH", "/collections/things/records/"+thing, tn.OwnerToken, map[string]any{"active": false}, nil)
	}
	platform.mustRequest(t, 200, "PATCH", "/collections/organizations/records/"+suspended.OrgID, platform.SUToken, map[string]any{"active": false}, nil)
	eventually(t, 15*time.Second, refused(offCreds))
	eventually(t, 15*time.Second, refused(suspendedCreds))
	if !strings.Contains(configYAML(t, peerHost), "blocklist:") {
		t.Fatal("setup: the revoked host is not on its peer's blocklist")
	}

	before := allRecords(t)
	platform.stop()

	serve(fresh.bin)
	compareRecords(t, before, allRecords(t))

	connect(t, liveCreds)
	js, err = jetstream.New(connect(t, userCreds))
	if err != nil {
		t.Fatal(err)
	}
	if kv, err := js.KeyValue(t.Context(), "twin"); err != nil {
		t.Errorf("the twin bucket: %v", err)
	} else if v, err := kv.Get(t.Context(), "thing.X.setpoint"); err != nil || string(v.Value()) != "21" {
		t.Errorf("the twin value: %v", err)
	}
	// Past pb-nats's 3s debounce, when a republished account would come back.
	holds(t, 5*time.Second, func() error {
		if err := refused(offCreds)(); err != nil {
			return fmt.Errorf("the deactivated Thing: %w", err)
		}
		if err := refused(suspendedCreds)(); err != nil {
			return fmt.Errorf("the suspended organization: %w", err)
		}
		return nil
	})

	// New work uses the stored signing keys: the NATS account's and the CA's.
	connect(t, thingCreds(t, tn.thing(t, map[string]any{"nats": nats, "nebula": none})))
	_, newHost := nebulaThing("10.42.0.12")
	for name, host := range map[string]string{"old": peerHost, "new": newHost} {
		yaml := configYAML(t, host)
		if !strings.Contains(yaml, "blocklist:") {
			t.Errorf("the %s host's config lost the blocklist", name)
		}
		var c config.C
		if err := c.LoadString(yaml); err != nil {
			t.Fatalf("the %s host's config does not parse: %v", name, err)
		}
		if _, err := nebula.Main(&c, true, "e2e", logging.NewLogger(io.Discard), nil); err != nil {
			t.Errorf("Nebula refuses the %s host's config: %v", name, err)
		}
	}

	upgraded := schemaParts(t)
	platform.stop()
	platform = fresh
	want := schemaParts(t)
	for name, v := range want {
		if upgraded[name] != v {
			t.Errorf("%s differs from a fresh install\n  upgraded: %.400s\n  fresh:    %.400s", name, upgraded[name], v)
		}
	}
	for name := range upgraded {
		if _, ok := want[name]; !ok {
			t.Errorf("%s exists only after an upgrade", name)
		}
	}
}

// floorBinary downloads the floor release and returns the binary's path.
func floorBinary(t *testing.T, dir string) string {
	t.Helper()
	ext := ".tar.gz"
	if runtime.GOOS == "windows" {
		ext = ".zip"
	}
	asset := runtime.GOOS + "_" + runtime.GOARCH + ext
	sum, ok := floorSums[asset]
	if !ok {
		t.Skipf("no v%s release for %s", upgradeFloor, asset)
	}
	client := &http.Client{Timeout: 2 * time.Minute}
	resp, err := client.Get(fmt.Sprintf(
		"https://github.com/stone-age-io/platform/releases/download/v%[1]s/stone-age_%[1]s_%[2]s", upgradeFloor, asset))
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	archive, err := io.ReadAll(resp.Body)
	if err != nil || resp.StatusCode != 200 {
		t.Fatalf("download v%s: status %d, err %v", upgradeFloor, resp.StatusCode, err)
	}
	if got := fmt.Sprintf("%x", sha256.Sum256(archive)); got != sum {
		t.Fatalf("v%s %s: sha256 %s, want %s", upgradeFloor, asset, got, sum)
	}

	name := "stone-age" + exeSuffix()
	bin, err := fileInArchive(archive, name)
	if err != nil {
		t.Fatal(err)
	}
	out := filepath.Join(dir, "floor-"+name)
	if err := os.WriteFile(out, bin, 0o755); err != nil {
		t.Fatal(err)
	}
	return out
}

func fileInArchive(archive []byte, name string) ([]byte, error) {
	if z, err := zip.NewReader(bytes.NewReader(archive), int64(len(archive))); err == nil {
		for _, f := range z.File {
			if path.Base(f.Name) == name {
				r, err := f.Open()
				if err != nil {
					return nil, err
				}
				defer r.Close()
				return io.ReadAll(r)
			}
		}
		return nil, fmt.Errorf("no %s in the zip", name)
	}
	gz, err := gzip.NewReader(bytes.NewReader(archive))
	if err != nil {
		return nil, err
	}
	for r := tar.NewReader(gz); ; {
		h, err := r.Next()
		if err != nil {
			return nil, fmt.Errorf("no %s in the tar: %w", name, err)
		}
		if path.Base(h.Name) == name {
			return io.ReadAll(r)
		}
	}
}

func collections(t *testing.T) []map[string]any {
	t.Helper()
	var list struct{ Items []map[string]any }
	platform.mustRequest(t, 200, "GET", "/collections?perPage=500", platform.SUToken, nil, &list)
	return slices.DeleteFunc(list.Items, func(c map[string]any) bool {
		return strings.HasPrefix(c["name"].(string), "_") // PocketBase's own
	})
}

// allRecords reads every record: collection, then id, then field.
func allRecords(t *testing.T) map[string]map[string]map[string]any {
	t.Helper()
	all := map[string]map[string]map[string]any{}
	for _, c := range collections(t) {
		name := c["name"].(string)
		// The queue drains by design.
		if c["type"] == "view" || name == "nats_publish_queue" {
			continue
		}
		all[name] = map[string]map[string]any{}
		for page, pages := 1, 1; page <= pages; page++ {
			var list struct {
				Items      []map[string]any
				TotalPages int
			}
			platform.mustRequest(t, 200, "GET", fmt.Sprintf("/collections/%s/records?perPage=500&sort=id&page=%d", name, page), platform.SUToken, nil, &list)
			for _, r := range list.Items {
				all[name][r["id"].(string)] = r
			}
			pages = list.TotalPages
		}
	}
	return all
}

// compareRecords fails on a record or a field value the upgrade lost or
// changed. It names the field and never prints the value, which can be a key.
func compareRecords(t *testing.T, before, after map[string]map[string]map[string]any) {
	t.Helper()
	n := 0
	for collection, records := range before {
		changed := map[string]int{}
		for id, old := range records {
			n++
			now, ok := after[collection][id]
			if !ok {
				t.Errorf("%s/%s is gone", collection, id)
				continue
			}
			for field, v := range old {
				if field != "updated" && !slices.Contains(changedByUpgrade, collection+"."+field) && asJSON(now[field]) != asJSON(v) {
					changed[field]++
				}
			}
		}
		for field, c := range changed {
			t.Errorf("%s.%s changed or went missing in %d of %d records", collection, field, c, len(records))
		}
	}
	if n < 500 {
		t.Errorf("compared only %d records: the setup is not a used installation", n)
	}
}

// schemaParts is each collection's rules, indexes, options and fields, keyed by
// name. Ids are left out: an upgraded database keeps its own.
func schemaParts(t *testing.T) map[string]string {
	t.Helper()
	parts := map[string]string{}
	for _, c := range collections(t) {
		name := c["name"].(string)
		for key, v := range c {
			switch key {
			case "id", "created", "updated":
			case "fields":
				for _, f := range v.([]any) {
					field := f.(map[string]any)
					delete(field, "collectionId")
					parts[name+" field "+field["name"].(string)] = asJSON(field)
				}
			case "indexes":
				var indexes []string
				for _, i := range v.([]any) {
					indexes = append(indexes, strings.Join(strings.Fields(strings.ReplaceAll(i.(string), "`", "")), " "))
				}
				slices.Sort(indexes)
				parts[name+" indexes"] = strings.Join(indexes, "\n")
			default:
				parts[name+" "+key] = asJSON(v)
			}
		}
	}
	return parts
}

func asJSON(v any) string {
	b, _ := json.Marshal(v)
	return string(b)
}
