# 201-2 Manual Test Report

## Test Information

| **Field** | **Details** |
| --- | --- |
| Test ID | 201-2 |
| Test Name | Past Date Selection Validation |
| Requirement ID(s) | FR-201 |
| Test Level | System |
| Tester | Shubhi Agarwal |
| Date | 2026-12-06 |
| Priority | Medium |

## Objective

Verify that the application prevents users from selecting past
dates when searching for flights and hotels.

## Preconditions

- The deployed Syncinary website is accessible.
- The user is logged in.
- Flight and hotel search pages are accessible.

## Test Environment

| **Field** | **Details** |
| --- | --- |
| Platform | Web |
| Browser | Google Chrome |
| Operating System | Windows |
| Application Version / Branch | 0.7.6 |

## Test Steps

| **Step** | **Action** | **Expected Result** | **Actual Result** | **Status**
| --- | --- | --- | --- | --- |
| 1 | Navigate to the flight search page and open the departure date picker. | Dates before the current date are disabled. | Past dates were disabled and could not be selected. | Pass |
| 2 | Attempt to select past departure and return dates. | The calendar prevents the selection of past dates. | The calendar successfully prevented past-date selection. | Pass |
| 3 | Navigate to the hotel search page and open the check-in and check-out date pickers. | Dates before the current date are disabled. | Past dates were disabled in the hotel date pickers. | Pass |
| 4 | Attempt to select past check-in and check-out dates. | The calendar prevents the selection of past dates. | Past check-in and check-out dates could not be selected. | Pass |
| 5 | Select valid future dates. | Valid future dates can be selected successfully. | Future dates were selectable in both flight and hotel search calendars. | Pass |

## Overall Result

**Status:** Pass

The flight and hotel date pickers successfully prevented
users from selecting past dates while allowing valid future
dates to be selected. Past-date searches are therefore
prevented at the UI level.

## Issues / Bugs Found

None.

## Evidence / Notes

Manual testing confirmed that past dates are disabled in
both flight and hotel search calendars, preventing users
from submitting searches for past travel dates.
