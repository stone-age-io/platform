package hooks

import "testing"

func TestTypePrefixPattern(t *testing.T) {
	for _, ok := range []string{"C", "CA", "CAM", "BLDG"} {
		if !TypePrefixPattern.MatchString(ok) {
			t.Errorf("prefix %q should be accepted", ok)
		}
	}
	// A digit would blur where the prefix ends and the random part begins.
	for _, bad := range []string{"ca", "C4", "CA-", "BLDGS", ""} {
		if TypePrefixPattern.MatchString(bad) {
			t.Errorf("prefix %q should be refused", bad)
		}
	}
}
