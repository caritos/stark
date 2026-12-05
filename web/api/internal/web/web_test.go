package web

import (
	"html"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/caritos/stark/internal/version"
)

func get(h http.Handler, method, target string, hdr ...string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, target, nil)
	for i := 0; i+1 < len(hdr); i += 2 {
		req.Header.Set(hdr[i], hdr[i+1])
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

var (
	h1Re  = regexp.MustCompile(`(?s)<h1[^>]*>\s*([^<\s][^<]*)</h1>`)
	tagRe = regexp.MustCompile(`(?s)<[^>]*>`)
)

// collapsed lower-cases s and turns every run of whitespace into one space, so page copy that
// wraps across source lines still matches a phrase.
func collapsed(s string) string {
	return strings.Join(strings.Fields(strings.ToLower(s)), " ")
}

// pageText is what a reader sees: tags replaced by spaces, entities decoded (&nbsp; becomes a
// space, &rsquo; an apostrophe), whitespace collapsed, lower-cased.
func pageText(body string) string {
	text := html.UnescapeString(tagRe.ReplaceAllString(body, " "))
	text = strings.NewReplacer("\u00a0", " ", "\u2019", "'", "\u2018", "'").Replace(text)
	return collapsed(text)
}

func TestPublicPagesHaveBodyText(t *testing.T) {
	h := Handler()
	for _, p := range []string{"/", "/faq", "/privacy", "/terms", "/support"} {
		t.Run(p, func(t *testing.T) {
			rec := get(h, http.MethodGet, p)
			if rec.Code != 200 {
				t.Fatalf("status = %d", rec.Code)
			}
			if ct := rec.Header().Get("Content-Type"); !strings.HasPrefix(ct, "text/html") {
				t.Fatalf("content-type = %q", ct)
			}
			body := rec.Body.String()
			if !h1Re.MatchString(body) {
				t.Errorf("no non-empty <h1>")
			}
			if !regexp.MustCompile(`(?s)<title>\s*\S`).MatchString(body) {
				t.Errorf("no non-empty <title>")
			}
			if !strings.Contains(body, `href="/static/style.css"`) {
				t.Errorf("does not link shared stylesheet")
			}
			if n := len(strings.TrimSpace(tagRe.ReplaceAllString(body, " "))); n < 200 {
				t.Errorf("only %d bytes of text", n)
			}
			if strings.Contains(body, "{{") || strings.Contains(body, "<script") {
				t.Errorf("template syntax or script found")
			}
		})
	}
}

func TestPrivacyDatedAndMentionsData(t *testing.T) {
	body := get(Handler(), http.MethodGet, "/privacy").Body.String()
	// Stark's policy: dated, says the app collects nothing, where the data lives, and how to ask.
	// Since the Apple write path (2026-11-15) Stark WRITES to Calendar and Reminders, still makes
	// no network connection itself, and plans, earlier attended marks and the import record for
	// Apple items live in a small file of Stark's own on the device. The Claude Code bridge was
	// removed on 2026-11-17 (TestPagesDoNotMentionClaudeCodeBridge). Since phase 3 (2026-11-17)
	// Stark no longer reads its own older .ics files: they stay on the device, untouched, until the
	// app is deleted, and there is no import any more (TestPagesDoNotOfferTheImport).
	// Whitespace collapsed: page copy wraps across source lines.
	lower := collapsed(body)
	for _, want := range []string{
		"LAST UPDATED: NOVEMBER 2026", "APPLE CALENDAR AND REMINDERS",
		"saves what you add, edit, complete or delete in Stark to Apple Calendar and Reminders",
		"<h2>WEATHER</h2>", "weather is optional and off by default", "the only time stark makes a network connection",
		"rounded to about 11 km", "met norway", "sends nothing else", "never stored",
		"the only network connection stark makes is the optional weather request",
		"<h2>APPLE WATCH</h2>", "sends the watch a copy of today's and tomorrow's event and reminder titles and times",
		"over the system's phone-to-watch link", "the watch keeps that copy on the watch",
		"the watch does not read your calendar or reminders itself and does not ask for access to them",
		"completing a reminder or adding an item on the watch sends the request back to your iphone",
		"dictation uses the system's speech recognition, which apple may process",
		"nothing else leaves your devices", "to us or anyone else", "see apple watch", "by bluetooth, wi-fi or apple's relay",
		"your own apple watch", "reminder or event content or metadata, except the copy",
		"small file of Stark's own on this device",
		"a record of which of Stark's older items the one-time import copied into Apple",
		"the share button in Weekly Review exports that week's summary",
		"which Apple syncs through iCloud if you use it",
		"never sent anywhere by Stark (like Stark's other files, it is part of your device backup)",
		"Stark no longer reads these old files", "untouched, as a backup", "deleted only when you delete the app",
		"<h2>CONTACTS</h2>", "contacts access is optional", "reads only the birth year of the people in your birthdays calendar", "never stored or sent anywhere by stark",
		"the first time stark loads a birthday from a calendar you show",
		"<h2>WIDGET</h2>", "the widget reads your calendar and reminders on your device", "shared with the widget", "only the ids of the calendars you hide",
		"unless you choose to share it", "collects no data", "on your device", "iCloud Backup", "support@caritos.com",
	} {
		if !strings.Contains(lower, strings.ToLower(want)) {
			t.Errorf("privacy missing %q", want)
		}
	}
	// Statements that stopped being true with the write path.
	for _, stale := range []string{"unless you turn it on", "temporary copy of your Stark data", "Stark cannot edit, complete or delete Apple items", "read-only.", "sending the same request again adds nothing", "Your reminders and events stay on your device", "still shows them and lets you change them", "does not ask for access to your contacts", "asks only for access to your calendars and reminders", "birthday event is on screen", "Stark itself makes no network connection", "Stark does not ask for access to your photos, location", "&mdash; Location data", "nothing is sent to us or any third party.", "<strong>Stark collects no data about you.</strong>", "the only thing that ever leaves your phone is the optional weather request", "the watch reads your calendar", "nothing is sent when you dictate", "Stark does not send your calendar or reminder data anywhere unless", "Stark does <strong>not</strong> collect, transmit, or store any of the following"} {
		if strings.Contains(lower, strings.ToLower(stale)) {
			t.Errorf("privacy still says %q", stale)
		}
	}
}

// Birthday ages (2026-11-17): the FAQ has an entry for the cake and the age, saying Contacts access
// is optional and that denying it still shows the cake without the age.
func TestFAQExplainsBirthdayAges(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"events on apple's birthdays calendar show a cake", "contacts access is optional", "reads only the birth year of the people in your birthdays calendar", "never stored or sent anywhere by stark",
		"birthday events keep the cake and show no age",
		"the first time stark loads a birthday from a calendar you show",
	} {
		if !strings.Contains(lower, strings.ToLower(want)) {
			t.Errorf("faq missing %q", want)
		}
	}
	// The prompt comes when a birthday is loaded, not when one is on screen.
	if strings.Contains(lower, "the first time one is on screen") {
		t.Error("faq still says the prompt comes when a birthday is on screen")
	}
}

// Join links and time zones (2026-11-18): the FAQ explains the Join button and the time zone card.
func TestFAQExplainsJoinLinksAndTimeZones(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"a join button for zoom, google meet, microsoft teams, webex and facetime links",
		"opened only when you tap it",
		"stark never loads or checks the link",
		"time zone card for events in another time zone",
		"all-day events and events with no time zone show no card",
		"a small video icon on its row in the list and in search, for timed events",
	} {
		if !strings.Contains(lower, want) {
			t.Errorf("faq missing %q", want)
		}
	}
}

// Weather (2026-11-18): the first network call. The FAQ explains it, says it is optional and what is sent.
func TestFAQExplainsWeather(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"weather is optional and off by default", "turn it on in settings", "approximate location rounded to about 11 km",
		"met norway", "sends nothing else", "never stored", "weather is the only network request stark itself makes",
	} {
		if !strings.Contains(lower, want) {
			t.Errorf("faq missing %q", want)
		}
	}
	if !strings.Contains(lower, "day, week and month views") {
		t.Error("faq weather entry does not name the Day, Week and Month views")
	}
	if strings.Contains(lower, "sends nothing anywhere") || strings.Contains(lower, "adds no network connection") {
		t.Error("faq still claims Stark sends nothing anywhere")
	}
}

// Offline claims must stay true with the optional weather request (2026-11-18).
func TestFAQOfflineAnswerMentionsWeather(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	if !strings.Contains(lower, "needs no connection except for the optional weather forecast") {
		t.Error("faq offline answer does not mention the weather exception")
	}
	if strings.Contains(lower, "stark never needs a connection") {
		t.Error("faq still says Stark never needs a connection")
	}
}

func TestHomePageDoesNotClaimNoNetwork(t *testing.T) {
	lower := strings.ToLower(get(Handler(), http.MethodGet, "/").Body.String())
	for _, stale := range []string{"stark itself sends nothing anywhere", "stark itself makes no network connection"} {
		if strings.Contains(lower, stale) {
			t.Errorf("home still says %q", stale)
		}
	}
}

func TestFAQExplainsCalendarSets(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"can i save sets of calendars", "create sets of calendars and reminder lists", "switch between them from the all calendars button",
		"a calendar you add later is not in an existing set", "sets are kept on this device",
	} {
		if !strings.Contains(lower, want) {
			t.Errorf("faq missing %q", want)
		}
	}
}

func TestFAQExplainsFocusFilter(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"can a focus switch my calendars", "calendar set", "turns off", "stays on this device",
	} {
		if !strings.Contains(lower, want) {
			t.Errorf("faq missing %q", want)
		}
	}
}

func TestFAQExplainsQuickAdd(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"type a phrase such as", "lunch with sarah at 1pm tomorrow", "tap the suggestion to apply it",
		"stark never fills in a date by itself", "works on your device only", "nothing is sent anywhere",
		"time ranges such as 1-2pm", "next friday", "every weekday",
	} {
		if !strings.Contains(lower, want) {
			t.Errorf("faq missing %q", want)
		}
	}
}

func TestFAQExplainsTemplates(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"how do templates work", "save as template", "never the date", "stays on this device",
	} {
		if !strings.Contains(lower, want) {
			t.Errorf("faq missing %q", want)
		}
	}
}

func TestFAQExplainsWatchApp(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"is there an apple watch app", "glance at up next", "complications", "complete a reminder", "add an item by voice",
		"your iphone sends the watch a copy", "completing and adding go through your iphone",
		"waiting for iphone", "out of date, open stark on your iphone", "speech recognition", "testflight",
		"the only network request stark itself makes", "does stark work offline", "the watch copy",
	} {
		if !strings.Contains(lower, want) {
			t.Errorf("faq missing %q", want)
		}
	}
	for _, stale := range []string{"the watch reads your calendar", "nothing is sent when you dictate", "available on the app store", "in the app store release", "weather is the only thing stark ever sends over the network", "everything else is read from and written to your device."} {
		if strings.Contains(lower, stale) {
			t.Errorf("faq still says %q", stale)
		}
	}
}

func TestFAQExplainsWidget(t *testing.T) {
	lower := strings.Join(strings.Fields(strings.ToLower(get(Handler(), http.MethodGet, "/faq").Body.String())), " ")
	for _, want := range []string{
		"is there a widget", "small and medium", "calendars you hide in stark", "open stark to allow calendar access",
		"lock screen", "how many items are left today",
	} {
		if !strings.Contains(lower, want) {
			t.Errorf("faq missing %q", want)
		}
	}
}

// Phase 3 (2026-11-17) removed Stark's own store and the import: no page may still offer the
// import, say Stark still shows its older items, or mention the "Not imported" mark.
func TestPagesDoNotOfferTheImport(t *testing.T) {
	for _, p := range []string{"/", "/faq", "/privacy", "/terms", "/support"} {
		// The text a reader sees: tags and entities would otherwise hide "<strong>Not</strong>
		// imported" or "until you&nbsp;import".
		lower := pageText(get(Handler(), http.MethodGet, p).Body.String())
		for _, gone := range []string{"Import Stark's own items", "still shows", "Not imported", "until you import", "hides its own copies", "Stark's older items, completing", "Stark's older events stay", "everything Stark saved in its own files"} {
			if strings.Contains(lower, strings.ToLower(gone)) {
				t.Errorf("%s still says %q", p, gone)
			}
		}
	}
}

// The edit sheet's Attended/Didn't attend buttons were removed on 2026-11-15 (7d16605) and the marks
// retired on 2026-12-05 (#124): marks can no longer be set anywhere, so no page may say they can,
// in any phrasing. A sentence offers marking when an offering verb (mark, record, tap, set, log)
// comes shortly before an attendance word, or an attendance word names a button, and the sentence
// does not say it is gone (no, not, no longer, never, removed, earlier versions).
var (
	sentenceRe   = regexp.MustCompile(`[^.?!]+[.?!]?`)
	offerMarkRe  = regexp.MustCompile(`\b(mark|marking|marks an?|record|recording|tap|set|log)\b[^.;:?!]{0,60}\b(attended|skipped|didn't attend|did not attend|attendance)\b`)
	markButtonRe = regexp.MustCompile(`\b(attended|skipped|didn't attend|did not attend)\b[^.;:?!]{0,20}\bbuttons?\b`)
	markGoneRe   = regexp.MustCompile(`\b(no|not|no longer|never|removed|earlier versions)\b`)
)

func offersAttendanceMarks(text string) []string {
	var offers []string
	for _, sentence := range sentenceRe.FindAllString(text, -1) {
		if (offerMarkRe.MatchString(sentence) || markButtonRe.MatchString(sentence)) && !markGoneRe.MatchString(sentence) {
			offers = append(offers, strings.TrimSpace(sentence))
		}
	}
	return offers
}

func TestOffersAttendanceMarksPhrasings(t *testing.T) {
	for _, offer := range []string{
		"You can mark an event as attended or skipped from its screen.",
		"Mark whether you attended.", "Tap Done if you attended.", "Can I record whether I attended?",
		"Tap Skipped on the event.", "Use the Attended button.", "Set an event to didn't attend.",
	} {
		if len(offersAttendanceMarks(pageText(offer))) == 0 {
			t.Errorf("not caught: %q", offer)
		}
	}
	for _, fine := range []string{
		"Stark no longer records them: the event screen has no attended or skipped buttons.",
		"What happened to attended and skipped marks on events?",
		"Any attended or skipped marks saved on Apple events by earlier versions.",
		"A monthly item on day 31 is skipped in months without that day; choose \"Last day of the month\" instead.",
	} {
		if got := offersAttendanceMarks(pageText(fine)); len(got) != 0 {
			t.Errorf("false alarm on %q: %q", fine, got)
		}
	}
}

func TestPagesDoNotSayAttendedMarksCanBeSet(t *testing.T) {
	for _, p := range []string{"/", "/faq", "/privacy", "/terms", "/support"} {
		text := pageText(get(Handler(), http.MethodGet, p).Body.String())
		for _, offer := range offersAttendanceMarks(text) {
			t.Errorf("%s offers to mark attendance: %q", p, offer)
		}
	}
}

// The Claude Code bridge was removed on 2026-11-17: no page may still describe it.
func TestPagesDoNotMentionClaudeCodeBridge(t *testing.T) {
	for _, p := range []string{"/", "/faq", "/privacy", "/terms", "/support"} {
		lower := strings.ToLower(get(Handler(), http.MethodGet, p).Body.String())
		for _, gone := range []string{"claude code", "stark://", "stark-claude", "pairing", "keychain", "bridge"} {
			if strings.Contains(lower, gone) {
				t.Errorf("%s still mentions %q", p, gone)
			}
		}
	}
}

func TestStaticETagAndContentLength(t *testing.T) {
	h := Handler()
	rec := get(h, http.MethodGet, "/static/style.css")
	if rec.Code != 200 {
		t.Fatalf("status = %d", rec.Code)
	}
	if !strings.HasPrefix(rec.Header().Get("Content-Type"), "text/css") {
		t.Errorf("content-type = %q", rec.Header().Get("Content-Type"))
	}
	etag := rec.Header().Get("ETag")
	if etag == "" {
		t.Fatal("no ETag")
	}
	if cl := rec.Header().Get("Content-Length"); cl != strconv.Itoa(rec.Body.Len()) || cl == "0" {
		t.Errorf("Content-Length = %q, body %d", cl, rec.Body.Len())
	}
	if cc := rec.Header().Get("Cache-Control"); cc != "no-cache" {
		t.Errorf("Cache-Control = %q", cc)
	}
	rec2 := get(h, http.MethodGet, "/static/style.css", "If-None-Match", etag)
	if rec2.Code != http.StatusNotModified || rec2.Body.Len() != 0 {
		t.Errorf("conditional: status %d body %d", rec2.Code, rec2.Body.Len())
	}
	head := get(h, http.MethodGet, "/", "If-None-Match", get(h, http.MethodGet, "/").Header().Get("ETag"))
	if head.Code != http.StatusNotModified {
		t.Errorf("page conditional status = %d", head.Code)
	}
}

func TestHeadHasLengthNoBody(t *testing.T) {
	rec := get(Handler(), http.MethodHead, "/faq")
	if rec.Code != 200 || rec.Body.Len() != 0 || rec.Header().Get("Content-Length") == "" {
		t.Errorf("status %d body %d CL %q", rec.Code, rec.Body.Len(), rec.Header().Get("Content-Length"))
	}
}

func TestPostRejected(t *testing.T) {
	if rec := get(Handler(), http.MethodPost, "/"); rec.Code != http.StatusMethodNotAllowed {
		t.Errorf("status = %d", rec.Code)
	}
}

func TestUnknownIs404HTML(t *testing.T) {
	h := Handler()
	for _, p := range []string{"/nope", "/faq/extra", "/static/missing.css", "/static/"} {
		rec := get(h, http.MethodGet, p)
		if rec.Code != http.StatusNotFound {
			t.Errorf("%s: status = %d", p, rec.Code)
		}
		if !strings.HasPrefix(rec.Header().Get("Content-Type"), "text/html") ||
			!strings.Contains(rec.Body.String(), "Page not found") ||
			!strings.Contains(rec.Body.String(), `href="/"`) {
			t.Errorf("%s: bad 404 body %q", p, rec.Body.String())
		}
	}
}

func TestDefaultHandlerServesTheHomePage(t *testing.T) {
	if rec := get(Handler(), http.MethodGet, "/"); rec.Code != 200 {
		t.Fatalf("/ status = %d", rec.Code)
	}
}

// ---------------------------------------------------------------- build id footer

const testBuildID = "20261027-abc1234"

var pageFiles = func() []string {
	var files []string
	for _, f := range pageRoutes {
		files = append(files, f)
	}
	return files
}()

func TestEveryEmbeddedPageSourceHasTheFooterPlaceholderOnce(t *testing.T) {
	entries, err := content.ReadDir("pages")
	if err != nil {
		t.Fatal(err)
	}
	routed := map[string]bool{}
	for _, f := range pageFiles {
		routed[f] = true
	}
	for _, e := range entries {
		name := "pages/" + e.Name()
		if !routed[name] {
			t.Errorf("%s is embedded but has no route in pageRoutes", name)
		}
		b, err := content.ReadFile(name)
		if err != nil {
			t.Fatal(err)
		}
		src := string(b)
		if n := strings.Count(src, pagePlaceholder); n != 1 {
			t.Errorf("%s contains %q %d times, want exactly 1", name, pagePlaceholder, n)
		}
		if !strings.Contains(src, `<footer class="site-footer">`) || !strings.Contains(src, `class="build-id"`) {
			t.Errorf("%s lacks the site-footer element with a build-id span", name)
		}
	}
}

func TestServedPagesShowTheInjectedBuildID(t *testing.T) {
	h := NewHandlerWithBuildID(testBuildID)
	for route := range pageRoutes {
		body := get(h, http.MethodGet, route).Body.String()
		if !strings.Contains(body, "Build "+testBuildID) {
			t.Errorf("%s: no %q in footer", route, "Build "+testBuildID)
		}
		if strings.Contains(body, pagePlaceholder) {
			t.Errorf("%s: placeholder left in the served page", route)
		}
	}
}

func TestDefaultHandlerUsesVersionBuildID(t *testing.T) {
	body := get(Handler(), http.MethodGet, "/").Body.String()
	if !strings.Contains(body, "Build "+version.BuildID) {
		t.Errorf("home page lacks Build %s", version.BuildID)
	}
	if body2 := get(NewHandlerWithBuildID(version.BuildID), http.MethodGet, "/").Body.String(); body2 != body {
		t.Errorf("NewHandlerWithBuildID and Handler disagree on the home page")
	}
}

func TestPageETagAndLengthFollowTheBuildID(t *testing.T) {
	a := get(NewHandlerWithBuildID("20261027-aaaaaaa"), http.MethodGet, "/faq")
	b := get(NewHandlerWithBuildID("20261028-bbbbbbb"), http.MethodGet, "/faq")
	if a.Header().Get("ETag") == "" || a.Header().Get("ETag") == b.Header().Get("ETag") {
		t.Errorf("ETag does not change with the id: %q vs %q", a.Header().Get("ETag"), b.Header().Get("ETag"))
	}
	if cl := a.Header().Get("Content-Length"); cl != strconv.Itoa(a.Body.Len()) {
		t.Errorf("Content-Length = %q, body %d", cl, a.Body.Len())
	}
}

func TestBuildIDIsHTMLEscaped(t *testing.T) {
	evil := `1"><script>alert(1)</script>&`
	h := NewHandlerWithBuildID(evil)
	for _, p := range []string{"/", "/app/", "/nope"} { // /app/ is the 404 page
		body := get(h, http.MethodGet, p).Body.String()
		if strings.Contains(body, "<script>alert") {
			t.Errorf("%s: unescaped id in %q", p, body)
		}
		if p != "/nope" && !strings.Contains(body, "&lt;script&gt;") && !strings.Contains(body, "&lt;script") {
			t.Errorf("%s: escaped id not present", p)
		}
	}
}

func TestInjectBuildIDReplacesEveryPlaceholderWithoutRescanning(t *testing.T) {
	got := string(injectBuildID([]byte("a @@X@@ b @@X@@"), "@@X@@", "ID"))
	if got != "a ID b ID" {
		t.Errorf("got %q", got)
	}
	if got := string(injectBuildID([]byte("no placeholder"), "@@X@@", "ID")); got != "no placeholder" {
		t.Errorf("got %q", got)
	}
	// the replacement text is never re-scanned
	if got := string(injectBuildID([]byte("@@X@@"), "@@X@@", "@@X@@")); got != "@@X@@" {
		t.Errorf("got %q", got)
	}
}

func TestNotFoundPagesHaveTheFooter(t *testing.T) {
	cases := []struct {
		name, path string
		status     int
	}{
		{"404", "/nope", http.StatusNotFound},
		{"404 under /app/", "/app/assets/nope.js", http.StatusNotFound},
		{"404 /app/", "/app/", http.StatusNotFound},
	}
	for _, c := range cases {
		rec := get(NewHandlerWithBuildID(testBuildID), http.MethodGet, c.path)
		body := rec.Body.String()
		if rec.Code != c.status {
			t.Errorf("%s: status %d", c.name, rec.Code)
		}
		if !strings.Contains(body, `<footer class="site-footer">`) || !strings.Contains(body, `<span class="build-id">Build `+testBuildID+`</span>`) {
			t.Errorf("%s: no footer with the build id in %q", c.name, body)
		}
		if strings.Contains(body, pagePlaceholder) {
			t.Errorf("%s: placeholder left", c.name)
		}
		if cl := rec.Header().Get("Content-Length"); cl != strconv.Itoa(rec.Body.Len()) {
			t.Errorf("%s: Content-Length %q vs body %d", c.name, cl, rec.Body.Len())
		}
		if et := rec.Header().Get("ETag"); et != "" {
			t.Errorf("%s: error page must not carry ETag %q", c.name, et)
		}
	}
}

func TestStaticServesNestedFiles(t *testing.T) {
	h := newHandler(fstest.MapFS{
		"style.css":         {Data: []byte("body{}")},
		"fonts/inter.woff2": {Data: []byte("woff2-bytes")},
		"fonts/deep/y.woff": {Data: []byte("deep")},
	})
	for target, ctype := range map[string]string{
		"/static/style.css":         "text/css",
		"/static/fonts/inter.woff2": "font/woff2",
		"/static/fonts/deep/y.woff": "font/woff",
	} {
		rec := get(h, http.MethodGet, target)
		if rec.Code != 200 || !strings.HasPrefix(rec.Header().Get("Content-Type"), ctype) {
			t.Errorf("%s: status %d, content-type %q", target, rec.Code, rec.Header().Get("Content-Type"))
		}
		if cl := rec.Header().Get("Content-Length"); cl != strconv.Itoa(rec.Body.Len()) || cl == "0" {
			t.Errorf("%s: Content-Length %q, body %d", target, cl, rec.Body.Len())
		}
		if rec.Header().Get("ETag") == "" {
			t.Errorf("%s: no ETag", target)
		}
	}
	// A directory, a missing file and traversal are never served as a listing or a file outside static/.
	for _, target := range []string{"/static/fonts", "/static/fonts/", "/static/fonts/missing.woff2", "/static/", "/static/fonts/../../web.go"} {
		if rec := get(h, http.MethodGet, target); rec.Code == 200 {
			t.Errorf("%s: got 200, want 404 or a redirect", target)
		}
	}
}

func TestRequireUITellsHowToBuildWhenEmpty(t *testing.T) {
	err := requireUI(fstest.MapFS{".gitkeep": {}})
	if err == nil || !strings.Contains(err.Error(), "pnpm build") || !strings.Contains(err.Error(), "web/scripts/sync-public.sh") {
		t.Fatalf("requireUI(empty) = %v, want an error naming pnpm build and web/scripts/sync-public.sh", err)
	}
	if err := requireUI(fstest.MapFS{"pages/index.html": {Data: []byte("x")}}); err != nil {
		t.Fatalf("requireUI(with pages) = %v", err)
	}
}

func TestStaticSkipsHiddenFiles(t *testing.T) {
	h := newHandler(fstest.MapFS{
		"style.css":   {Data: []byte("body{}")},
		".DS_Store":   {Data: []byte("junk")},
		"fonts/.nope": {Data: []byte("junk")},
	})
	for _, target := range []string{"/static/.DS_Store", "/static/fonts/.nope"} {
		if rec := get(h, http.MethodGet, target); rec.Code != http.StatusNotFound {
			t.Errorf("%s: got %d, want 404", target, rec.Code)
		}
	}
	if rec := get(h, http.MethodGet, "/static/style.css"); rec.Code != http.StatusOK {
		t.Errorf("style.css: got %d", rec.Code)
	}
}

func TestEtagMatchesForms(t *testing.T) {
	const tag = `"abc123"`
	for _, tc := range []struct {
		header string
		want   bool
	}{
		{tag, true},
		{`W/` + tag, true},
		{`"other", ` + tag, true},
		{`"other" ,  ` + tag + ` , "third"`, true},
		{"*", true},
		{`"other"`, false},
		{`abc123`, false}, // unquoted is not a valid entity-tag
		{"", false},
		{`,`, false},
	} {
		if got := etagMatches(tc.header, tag); got != tc.want {
			t.Errorf("etagMatches(%q) = %v, want %v", tc.header, got, tc.want)
		}
	}
}

func TestHeadWithMatchingIfNoneMatchIs304WithoutBody(t *testing.T) {
	h := Handler()
	etag := get(h, http.MethodGet, "/faq").Header().Get("ETag")
	rec := get(h, http.MethodHead, "/faq", "If-None-Match", etag)
	if rec.Code != http.StatusNotModified || rec.Body.Len() != 0 {
		t.Errorf("status %d, body %d", rec.Code, rec.Body.Len())
	}
}

func TestErrorPagesHaveContentLengthAndNoETag(t *testing.T) {
	for name, rec := range map[string]*httptest.ResponseRecorder{
		"404":      get(Handler(), http.MethodGet, "/nope"),
		"404 /app": get(Handler(), http.MethodGet, "/app"),
	} {
		if cl := rec.Header().Get("Content-Length"); cl != strconv.Itoa(rec.Body.Len()) || cl == "0" {
			t.Errorf("%s: Content-Length %q, body %d", name, cl, rec.Body.Len())
		}
		if et := rec.Header().Get("ETag"); et != "" {
			t.Errorf("%s: error page must not carry ETag %q", name, et)
		}
	}
}

func TestNestedStaticAssetsAreServedUnmodifiedWithTheBuildID(t *testing.T) {
	h := newHandlerWithBuildID(fstest.MapFS{
		"style.css":         {Data: []byte("/* @@BUILD_ID@@ __BUILD_ID__ */")},
		"fonts/inter.woff2": {Data: []byte("woff2 @@BUILD_ID@@")},
	}, testBuildID)
	for p, want := range map[string]string{
		"/static/style.css":         "/* @@BUILD_ID@@ __BUILD_ID__ */",
		"/static/fonts/inter.woff2": "woff2 @@BUILD_ID@@",
	} {
		if got := get(h, http.MethodGet, p).Body.String(); got != want {
			t.Errorf("%s was modified: %q", p, got)
		}
	}
	for _, p := range []string{"/", "/nope"} {
		if body := get(h, http.MethodGet, p).Body.String(); !strings.Contains(body, "Build "+testBuildID) {
			t.Errorf("%s: no build id in the footer", p)
		}
	}
	if body := get(newHandler(fstest.MapFS{}), http.MethodGet, "/").Body.String(); !strings.Contains(body, "Build "+version.BuildID) {
		t.Errorf("newHandler does not use version.BuildID")
	}
}

// A public page asked for with a trailing slash ("/terms/", typed by habit or added by a link)
// is a 301 to the slash-free page, keeping the query. The Location is relative (a path), so
// behind a TLS-terminating proxy the browser keeps the https scheme it used. Anything that is
// not a page with a slash added is not redirected.
func TestPageWithTrailingSlashRedirects(t *testing.T) {
	h := Handler()
	for _, tc := range []struct{ target, want string }{
		{"/terms/", "/terms"},
		{"/faq/", "/faq"},
		{"/privacy/", "/privacy"},
		{"/support/?ref=x", "/support?ref=x"},
	} {
		rec := get(h, http.MethodGet, tc.target)
		if rec.Code != http.StatusMovedPermanently || rec.Header().Get("Location") != tc.want {
			t.Errorf("GET %s = %d Location %q, want 301 %q", tc.target, rec.Code, rec.Header().Get("Location"), tc.want)
		}
	}
	if rec := get(h, http.MethodHead, "/terms/"); rec.Code != http.StatusMovedPermanently {
		t.Errorf("HEAD /terms/ = %d, want 301", rec.Code)
	}
	for _, p := range []string{"/nope/", "/static/style.css/", "//"} {
		if rec := get(h, http.MethodGet, p); rec.Code != http.StatusNotFound {
			t.Errorf("GET %s = %d, want 404", p, rec.Code)
		}
	}
	if rec := get(h, http.MethodGet, "/"); rec.Code != http.StatusOK {
		t.Errorf("GET / = %d, want 200", rec.Code)
	}
}

// Stark ships no React app (2026-11-01): /app, /app/ and anything under it are the ordinary 404
// page, byte for byte the same as /nope, never a redirect, an SPA index or an asset.
func TestAppPathsAreThe404Page(t *testing.T) {
	h := Handler()
	nope := get(h, http.MethodGet, "/nope")
	for _, p := range []string{"/app", "/app/", "/app/index.html", "/app/notes/1", "/app/assets/index-abc.js", "/app/favicon.svg", "/app/login"} {
		rec := get(h, http.MethodGet, p)
		if rec.Code != http.StatusNotFound {
			t.Errorf("GET %s = %d, want 404", p, rec.Code)
		}
		if rec.Body.String() != nope.Body.String() {
			t.Errorf("GET %s: body is not the 404 page: %q", p, rec.Body.String())
		}
		if loc := rec.Header().Get("Location"); loc != "" {
			t.Errorf("GET %s: Location %q, want none", p, loc)
		}
	}
}

// The unqualified "Stark sends none of your calendar or reminder data anywhere" stopped being true
// with the Apple Watch app (the iPhone sends the watch a copy). Every place that says it, in the
// app's strings too, must say "to us or anyone else" and name the watch copy.
func TestDataClaimsAreQualifiedForTheWatchEverywhere(t *testing.T) {
	root := filepath.Join("..", "..", "..", "..")
	files := []string{
		"ios/App/Stark/Info.plist", "ios/App/Stark/StarkWidget-Info.plist",
		"ios/App/Stark/Stark/AccessRequiredView.swift", "ios/App/Stark/Stark/AppleSettingsView.swift",
		"ios/App/Stark/Stark/FAQView.swift", "web/public/pages/faq.html", "web/public/pages/privacy.html",
	}
	stale := []string{
		"sends none of your calendar or reminder data anywhere.",
		"sends no calendar or reminder data anywhere.",
		"or send them anywhere.",
		"thing stark ever sends over the network",
		"thing stark ever sends over the network",
	}
	for _, f := range files {
		b, err := os.ReadFile(filepath.Join(root, f))
		if err != nil {
			t.Fatalf("%s: %v", f, err)
		}
		lower := strings.Join(strings.Fields(strings.ToLower(string(b))), " ")
		for _, bad := range stale {
			if strings.Contains(lower, bad) {
				t.Errorf("%s still says %q", f, bad)
			}
		}
	}
	for _, f := range []string{"ios/App/Stark/Info.plist", "ios/App/Stark/StarkWidget-Info.plist", "ios/App/Stark/Stark/AccessRequiredView.swift", "ios/App/Stark/Stark/AppleSettingsView.swift"} {
		b, _ := os.ReadFile(filepath.Join(root, f))
		if !strings.Contains(string(b), "to us or anyone else") {
			t.Errorf("%s does not qualify the data claim with \"to us or anyone else\"", f)
		}
	}
	ff, _ := os.ReadFile(filepath.Join(root, "ios/App/Stark/Stark/FAQView.swift"))
	if !strings.Contains(string(ff), "Out of date, open Stark on your iPhone") {
		t.Error("in-app FAQ watch entry lacks the Out of date wording")
	}
}
