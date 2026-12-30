## Searching inside the schedule

The full-screen Apple TV schedule and the timetable on iPhone, iPad and Mac have their own results. This walkthrough starts after entering Live TV. Find a station in the schedule, move down, and keep reading while the programme changes. Return from programme details or cancel opening a channel. Then look for a programme that ends and recover by changing the query. A still-valid station should remain visible without a loading or empty state. A new search may replace the list. A cancelled search must never overwrite a later one.

Before changing either schedule, I walked all 236 links across 86 editable frames of `design/Guide Search Continuity.figcraft` in Present. Start at R00 and R11 on iPhone, R22 and R33 on iPad, R44 and R55 on Mac, and R66 and R76 on TV for English and German respectively. The original drawing of the first iPhone row wrapped into the action. The revised frame uses one time and title. It uses fictional listings and original shapes.

- In the [iPhone list](previews/guide-search-phone.png) and on [iPad after the change](previews/guide-search-pad.png), the clock stands for the next update. Use the first row for details, then return or start playback, retry and cancel. The [Mac list](previews/guide-search-mac.png) uses the same station order and return path.
- On [Apple TV](previews/guide-search-tv.png) Select opens the station directly. Keep the focus on the same station if it remains in the results. Moving away and back should select the adjacent stations in order. The focus outline in the study cannot establish remote behaviour.
- The search field links to the Match Day shortcut. Advance to expiry and change the term to recover. The prototype compresses typing, the timer, the error and the scroll into links. The app keeps native controls. There is no destructive action or provider change. CarPlay and the legacy player have separate navigation.

### Starting points in the simulator

The unchanged schedules cleared their result arrays on every minute change. Both runs used the built-in synthetic lineup on 27.3. The phone had the English app over German. The TV had German over English.

- On iPhone the first test did not scroll through enough programmes to reach station 16. The revised test used a nearer station, preserving the timing check. The [Field 3 4K row](native/guide-search-phone-list.png) disappeared 44 seconds into the wait. The list briefly showed a spinner and [returned higher up](native/guide-search-phone-reset.png) with Field 2 HD visible.
- The Apple TV fixture started the guide with the Field search already entered. The first script tried to read the first row after it was offscreen. With a fixed expected identifier the simulated remote [focused Field 12 4K](native/guide-search-tv-list.png). After 53 seconds of waiting, focus [returned to the query](native/guide-search-tv-reset.png) and the list began with Field 1 HD again.

The revised implementation keys completed results by the term, station revision and scope. The schedule also checks the station count. The current minute triggers an update only during search. A new search can show progress. An update of the same search keeps the current rows and replaces them together after cancellation checks. The model test covers the channel schedule and programme-only matching at the exact end time, with a different station order from the library.
