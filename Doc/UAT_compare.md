# Syncinary: comparison of the two UAT result sets

## Summary

The final-release UAT shows higher average satisfaction, navigation and collaboration ratings than the first UAT. Respondents continued to value shared planning and having flights, hotels, activities and expenses in one application. All seven final-round respondents reported that group updates always appeared correctly, and six said they completely met their group's trip-planning needs.

The results also show unfinished usability and reliability work. Flight search continued to require assistance for most final-round respondents. Feedback identified a missing outbound flight, possible failures with unusual numeric inputs and AI suggestions, and continuing navigation and calendar-view requests. These are respondent reports, not independently reproduced defects.

## Participants and comparison limits

| Measure | First UAT | Final-release UAT |
| --- | --- | --- |
| Response dates recorded in workbook | October 30–November 1, 2026 | December 6, 2026 |
| Responses | 12 | 7 |
| Previous Syncinary use | 0/12 | 6/7 |
| Roles | 4 organizers, 8 travelers | 3 organizers, 4 members |
| Recorded groups | 4 groups, 3 responses each | No group identifier collected |

These are descriptive comparisons of small samples, not a matched before-and-after study. Prior familiarity differs substantially, and the workbooks do not establish which respondents participated in both rounds. Several task questions changed or were split into separate features. Higher ratings cannot by themselves establish that a particular code change caused an improvement.

## Comparable ratings

Means are calculated directly from the recorded 1–5 numeric responses; all 12 first-round and all 7 final-round respondents answered each question below. Changes are rating points, calculated before rounding.

| Measure | First UAT | Final UAT | Change |
| --- | ---: | ---: | ---: |
| Navigation | 3.83 | 4.29 | +0.45 |
| Finding features | 4.08 | 4.00 | -0.08 |
| Clear instructions, buttons and labels | 4.50 | 4.57 | +0.07 |
| Use without additional guidance | 3.92 | 4.14 | +0.23 |
| Collaboration | 4.50 | 4.71 | +0.21 |
| Overall satisfaction | 4.17 | 4.43 | +0.26 |

Navigation has the largest increase among these shared measures. Finding features is slightly lower in the final round, consistent with comments that navigation still needs polishing. Overall satisfaction was 4 or 5 for 11/12 first-round respondents and 7/7 final-round respondents.

Sources: first UAT `Form Responses 1!S2:Z13`; final UAT `Form Responses 1!T2:X8` and `AF2:AF8`. Only equivalent rating questions are compared; no combined overall score is calculated.

## Task completion and assistance

Each fraction below is **completed without assistance / respondents who attempted the task**. Excluded responses are “Not tested / Feature unavailable” in the first UAT and “Did not need this feature” in the final UAT. These exclusions have different meanings. Arrows identify changed question wording; the two search rows repeat the same first-round combined question and must not be added together.

| Task | First UAT | Final UAT |
| --- | --- | --- |
| Account/onboarding → account/login | 10/12 (83.3%); 2 assisted | 5/6 (83.3%); 1 assisted; 1 excluded |
| Group creation/joining → inviting/joining | 9/12 (75.0%); 3 assisted | 5/6 (83.3%); 1 assisted; 1 excluded |
| Individual preferences | 9/12 (75.0%); 3 assisted | 5/7 (71.4%); 2 assisted |
| Flights and hotels → flight search | 5/12 (41.7%); 7 assisted | 3/7 (42.9%); 4 assisted |
| Flights and hotels → hotel search | 5/12 (41.7%); 7 assisted | 3/6 (50.0%); 3 assisted; 1 excluded |
| Travel recommendations | 5/7 (71.4%); 2 assisted; 5 excluded | 6/7 (85.7%); 1 assisted |
| Add itinerary activities → itinerary creation | 10/12 (83.3%); 2 assisted | 4/7 (57.1%); 3 assisted |
| Edit/remove itinerary entries → itinerary editing | 8/12 (66.7%); 4 assisted | 5/7 (71.4%); 2 assisted |
| Expenses and cost splits → expense tracking | 10/12 (83.3%); 2 assisted | 6/7 (85.7%); 1 assisted |
| Viewing shared updates | 10/12 (83.3%); 2 assisted | 5/7 (71.4%); 2 assisted |

The final UAT additionally recorded independent group creation for 6/6 users who needed it and independent expense splitting for 6/6 users who needed it, with one exclusion for each. The first UAT recorded sign-out/sign-in completion without assistance for 10/12 users, with two assisted completions; the final survey did not repeat that task.

All attempted task responses in both workbooks were marked completed, either independently or with help. This does not mean that every workflow was independently usable or free of defects. Recommendations were untested/unavailable for 5/12 first-round respondents but were completed by all seven final-round respondents. Flight search remained a priority: 4/7 final-round respondents needed help. Independent itinerary creation was also lower in the final sample, although wording and participants differed.

Sources: first UAT `G2:P13`; final UAT `E2:P8`, both on `Form Responses 1`.

## Reliability and final-release acceptance

| Evidence | First UAT | Final UAT |
| --- | --- | --- |
| Shared updates | 11/12 reported all changes appeared; 1/12 reported some missing changes | 7/7 selected “Always” |
| Responsiveness | 6/12 reported no noticeable delays; 6/12 reported minor delays | Mean responsiveness rating 4.86/5; different question, so not directly comparable |
| Issue reporting | Open-ended error question; no comparable yes/no bug rate | 2/7 “Yes,” 4/7 “No,” 1/7 “Unsure” |
| Impact of issues | 2/12 selected a clear error message but inability to continue | Both respondents reporting bugs selected “Minor inconvenience” |
| Plan met group needs | Not asked | 6/7 completely; 1/7 partially |
| Needed another planning app/site, excluding provided booking links | Not asked | 0/7 |
| More effective than usual planning method | Not asked | 6/7; 1/7 about the same |
| Confidence information was saved | Not asked | 4.71/5 |
| Likelihood of using for a real trip | Not asked | 4.29/5 |

The final survey supports positive acceptance within the tested sessions, but “minor inconvenience” is the respondent's impact rating, not a technical severity assessment. A report that an input could crash the website still warrants investigation. Neither survey proves that earlier defects were fixed simply because they were not mentioned again.

Sources: first UAT `AA2:AD13`; final UAT `Q2:R8`, `Z2:AH8`, on `Form Responses 1`.

## Feedback themes across the rounds

| Theme | First UAT feedback | Final UAT feedback and interpretation |
| --- | --- | --- |
| Centralized planning and collaboration | Fast synchronization, shared itinerary and cost sharing were valued | Respondents emphasized having all planning tools together; shared-update responses were uniformly positive |
| Flight workflow | Search, selection and adding flights were frequently described as confusing or poorly integrated | Assistance remained common; one respondent reported the return flight saving without the outbound flight |
| Navigation and discoverability | Moving between itinerary, search and costs required returning to the main menu | One respondent described the flow as rigid; feature-finding ratings did not improve |
| Itinerary presentation | Requests for date ranges, a calendar/grid and easier multi-day planning | A calendar view was requested again; another respondent suggested multiple trips within one group |
| Invitations | Confusion about invite links versus codes and whether an email invitation had been sent | One respondent noted that invite codes were case-sensitive; this alone does not establish a defect |
| Reliability and validation | Group deletion reportedly crashed the page; edited flight dates sometimes needed a member-side reload; delayed verification email | Reports included excessive-precision expense percentages potentially crashing the site, numeric/symbol-only activities breaking AI suggestions, uncapped/scientific-notation budgets, a broad flight-date range and a nine-person flight limit |
| Costs and preferences | Requests for clearer personal-budget labeling and more visible preferences/budgets | One respondent said planned items did not appear in costs; another wanted a link from group preferences to personal preferences |

Sources: first UAT `Q2:R13` and `AD2:AG13`; final UAT `AC2:AC8` and `AI2:AK8`, on `Form Responses 1`. Themes summarize comments without treating every suggestion or product limit as a confirmed bug.

## Recommended follow-up

1. Reproduce and test the reported outbound-flight save problem, high-precision expense inputs and numeric/symbol-only AI suggestion failures.
2. Simplify flight/hotel search and itinerary creation, then retest with first-time users without coaching.
3. Clarify how planned items become expenses, the distinction between personal and group preferences, and invitation-code handling.
4. Evaluate the repeated calendar/date-range request and the newer multiple-trips-per-group suggestion.
5. Run targeted regression checks for the earlier group-deletion, edited-date synchronization and invitation-confirmation reports. Their absence from final-round comments is not closure evidence.

These priorities are recommendations derived from the survey feedback, not verified issue statuses or claims about fixes already delivered.

## Source workbooks and method

- [First UAT — User Testing & Feedback Survey](https://github.com/PrishaB/Syncinary/blob/main/Doc/Syncinary%20%E2%80%94%20User%20Testing%20%26%20Feedback%20Survey%20%28Responses%29%20%281%29.xlsx): `Form Responses 1!A1:AG13`.
- [Final-release UAT — User Acceptance Testing](https://github.com/PrishaB/Syncinary/blob/main/Doc/Syncinary%20%E2%80%94%20Final%20Release%20User%20Acceptance%20Testing%20%28Responses%29.xlsx): `Form Responses 1!A1:AK8`.

The comparison uses the two repository workbooks directly. Each non-header response row counts once. Blank free-text answers are not treated as “no issue”; non-use/unavailable task responses are excluded from attempted-task denominators. Ratings use arithmetic means and are rounded to two decimal places. Workbook timestamps have no timezone annotation, so the dates above follow their recorded calendar values. Source workbooks were not modified.
