# 102-4 Manual Test Report

## Test Information

| **Field** | **Details** |
| --- | --- |
| Test ID | N-102-4 |
| Test Name | Search Result Freshness and Page Reload |
| Requirement ID(s) | NFR-102 |
| Test Level | System |
| Tester | Shubhi Agarwal |
| Date | 2026-12-06 |
| Priority | Medium |

## Objective

Verify that search results are refreshed after new searches
and browser reloads, ensuring that displayed results reflect
the current search parameters rather than previously
displayed results.

## Preconditions

- The deployed Syncinary website is accessible.
- The user is logged in.
- The production proxy is operational.
- The testing device has an active internet connection.

## Test Environment

| **Field** | **Details** |
| --- | --- |
| Platform | Web |
| Browser | Google Chrome |
| Operating System | Windows 11 |
| Application Version / Branch | 0.7.3 |

## Test Steps

| **Step** | **Action** | **Expected Result** | **Actual Result** | **Pass** |
| --- | --- | --- | --- | --- |
| 1 | Navigate to the flight search page and perform a search using valid travel dates. | Search results are retrieved and displayed for the selected dates. | Flight search results were successfully retrieved and displayed. | Pass |
| 2 | Reload the browser page. | The application reloads successfully without errors. | The application reloaded and redirected the user to the My Groups page. | Pass |
| 3 | Navigate back to the flight search page. | The search page is accessible without errors. | The flight search page opened successfully. | Pass |
| 4 | Select different travel dates and submit a new search. | Search results reflect the newly selected travel dates. | New search results were displayed corresponding to the updated travel dates. | Pass |

## Overall Result

**Status:** Pass

The application successfully retrieved search results before
and after reloading the browser. The results displayed after
reloading reflected the updated travel dates.

## Issues / Bugs Found

None observed during the completed test steps.

## Evidence / Notes

- Screenshots taken before and after reloading demonstrate
  that search results reflect the newly selected travel dates.
- Reloading the application redirects the user to the
  My Groups page without retaining previous search results.
- Price and availability accuracy are covered separately
  under test case N-102-1.

### Screenshots
![Search Results Before Reload](shubhi_manual_test_images/flight_results_1.jpg)

![Search Results After Reload](shubhi_manual_test_images/flight_results_2.jpg)
