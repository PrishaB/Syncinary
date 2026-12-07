# Manual Test Report

## Test Information

| Field | Details |
| --- | --- |
| Test ID | UAT-2 |
| Test Name | Final Release User Acceptance Testing: plan a real group trip end to end |
| Requirement ID(s) | FR-101, FR-103, FR-104, FR-201, FR-202, FR-301, FR-302, FR-401, NFR-101 |
| Test Level | System (User Acceptance) |
| Tester | Syncinary team (facilitators); 7 participants |
| Date | 12/06/2026 |
| Priority | High |

## Objective

Validate that Syncinary's final release lets real groups plan an actual trip together from start to finish: accounts, groups and invites, preferences, flight and hotel search, AI travel recommendations, itinerary creation and editing, the trip map, and shared expenses. The second round focuses on whether the app meets real planning needs, not only whether first-time users can finish scripted tasks (UAT-1, Oct 30 – Nov 1, 2026).

## Participants

Names are not recorded, for participant privacy. All 7 participants used Syncinary to plan a real trip with their own group, so they represent our target users: friends or classmates coordinating a shared trip.

| # | Role in the session | Plans group trips | Why they represent our users |
| --- | --- | --- | --- |
| P1 | Group member | Rarely | Planned a real trip as a member who follows the organizer's lead, like most people in a travel group. |
| P2 | Group organizer | Occasionally (1–2 times per year) | Organizes a trip once or twice a year, the typical Syncinary admin. |
| P3 | Group member | Rarely | A member who explored edge cases while planning a real trip, as curious users will. |
| P4 | Group organizer | Frequently (3+ times per year) | An experienced organizer who already plans several group trips a year. |
| P5 | Group organizer | Frequently (3+ times per year) | A frequent organizer who compares Syncinary against their usual tools. |
| P6 | Group member | Rarely | A first-time Syncinary user joining a friend's trip, the way most members arrive. |
| P7 | Group member | Rarely | An occasional traveler who relies on the group and needed the most help, so they show where the app is hardest for casual users. |

## Preconditions

- Participants have a real upcoming or planned group trip; 6 of 7 had used Syncinary before.
- The deployed web app and the /recommendations proxy (Cloud Run) are running on the final release build.
- Each group has an organizer (admin) account and at least one member account.

## Test Environment

| Field | Details |
| --- | --- |
| Platform | Web |
| Browser | Participants' own browsers |
| Operating System | Participants' own devices |
| Application Version / Branch | main (final release, deployed 12/06/2026) |

## Test Steps

Participants planned their own trip as a group, then answered the [Final Release UAT survey](https://docs.google.com/spreadsheets/d/1dq2pX4sXCy-ofXSICLVA0RmUqG1BOiTxX68xV4mY6yM/edit?gid=216200718#gid=216200718). Results are per task across the 7 participants ("unaided" = completed without assistance).

| Step | Action | Expected Result | Actual Result | Status |
| --- | --- | --- | --- | --- |
| 1 | Create an account and log in | Account works without help | 5 of 6 who needed it unaided, 1 with help (P1 already had an account) | Pass |
| 2 | Create a group | Group created | 6 of 6 who needed it unaided | Pass |
| 3 | Invite members or join a group | Members join the trip | 5 of 6 who needed it unaided, 1 with help; P3 noted the invite code is case-sensitive | Pass |
| 4 | Set individual travel preferences | Preferences saved | 5 of 7 unaided, 2 with help | Pass |
| 5 | Search for flights | Flights found and saved | 3 of 7 unaided, 4 with help; P4's outbound flight was not saved at first | Pass with issues |
| 6 | Search for hotels | Hotels found | 3 unaided, 3 with help, 1 did not need it | Pass |
| 7 | Get AI travel recommendations | Relevant suggestions shown | 6 of 7 unaided, 1 with help | Pass |
| 8 | Create the itinerary | Items added to the shared plan | 4 of 7 unaided, 3 with help | Pass |
| 9 | Edit the itinerary | Items updated | 5 of 7 unaided, 2 with help | Pass |
| 10 | Track and split expenses | Costs recorded and split | Tracking: 6 of 7 unaided, 1 with help. Splitting: 6 of 6 who needed it unaided | Pass |
| 11 | View shared group updates | Other members' changes appear | 5 of 7 unaided, 2 with help; all 7 said changes always appeared | Pass |
| 12 | Finish a trip plan | Plan meets the group's needs | 6 of 7 "Completely", 1 "Partially" (P7); none needed another app or website | Pass |

Survey ratings (1–5): navigation 4.3, finding features 4.0, clear labels 4.6, no extra guidance needed 4.1, collaboration 4.7, met trip needs 4.6, responsive 4.9, confident data was saved 4.7, overall satisfaction 4.4, likely to use for a real trip 4.3. 6 of 7 rated Syncinary more effective than their usual planning method; 1 rated it about the same.

## Overall Result

**Status:** Pass

6 of 7 participants built a trip plan that fully met their group's needs, and the seventh (P7, a casual traveler who needed help on most tasks) partly met them. No one needed another app. Two participants hit bugs, which they rated a minor inconvenience. Flight saving and input validation need fixes before the final demo.

## Issues / Bugs Found

- Flights: P4's return flight was saved but the outbound flight was not, at first.
- Input validation (P3): budget has no cap and accepts scientific notation; flight dates allow 2025–2029; a split percentage with more than 5 decimals can crash the page; flights cap at 9 travelers.
- AI recommendations (P3): suggesting an activity that is only a number or symbols, then asking for AI suggestions, breaks the AI suggestions ([#296](https://github.com/PrishaB/Syncinary/issues/296)).
- Invites (P3): invite codes are case-sensitive.
- Expenses (P2): planned items do not appear on the costs screen.
- Related bug reports: [#296](https://github.com/PrishaB/Syncinary/issues/296) (AI suggestions break on a symbol-only activity title). The other issues are being filed as GitHub issues with the `bug` label.

## Evidence / Notes

Participant quotes:

- "Smooth UI, very responsive, I like the map feature where events are visualized." (P1)
- "Ability to recommend plans to others and see all ideas in a joint space." (P2)
- "Everything from flights, hotels, expenses as well as activities all in one place on a single dashboard to plan as a group." (P4)
- "It was a little confusing to navigate at first." (P5, on page flow)
- "I liked how convenient it was to find hotels and flights which is quite difficult." (P6)
- "Everything at one place and easy to collaborate with the group members." (P7)

Requests: a calendar view of events instead of the drop-down list (P1), planned items on the costs screen (P2), several trips inside one group (P4), and smoother page-to-page flow (P5).

Raw responses: [Syncinary — Final Release User Acceptance Testing (Responses)](https://docs.google.com/spreadsheets/d/1dq2pX4sXCy-ofXSICLVA0RmUqG1BOiTxX68xV4mY6yM/edit?gid=216200718#gid=216200718).
