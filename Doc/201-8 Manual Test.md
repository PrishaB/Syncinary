# 201-8 Manual Test Report

## Test Information

| **Field** | **Details** |
| --- | --- |
| Test ID | 201-8 |
| Test Name | Production Configuration Testing |
| Requirement ID(s) | FR-201 |
| Test Level | System |
| Tester | Shubhi Agarwal |
| Date | 2026-12-06 |
| Priority | High |

## Objective

Verify that the deployed Syncinary application successfully retrieves flight and hotel search results using the production proxy rather than a hardcoded localhost URL. Confirm that the application works from a device other than the developer machine without requiring a locally running Express proxy.

## Preconditions

- The Syncinary website and production proxy are deployed and accessible.
- A valid user account is available.
- The testing device has an active internet connection.
- No local Express proxy is running on the testing device.

## Test Environment

| **Field** | **Details** |
| --- | --- |
| Platform | Web |
| Browser | Google Chrome |
| Operating System | Windows |
| Application Version / Branch | Version 0.7.6 |
| Website | https://syncinary.com |

## Test Steps

| **Step** | **Action** | **Expected Result** | **Actual Result** | **Status** | 
| --- | --- | --- | --- | --- |
| 1 | Open the deployed Syncinary website on a device other than the developer machine. | The website loads successfully without requiring a local server. | The deployed website loaded successfully and displayed the login page without errors. | Pass|
| 2 | Log in and navigate to the flight and hotel search pages. | Both search pages are accessible without errors. | Login and navigation to the flight and hotel search page were successful.| Pass|
| 3 | Enter valid flight and hotel search parameters and submit the searches. | Flight and hotel search results are successfully retrieved and displayed. | Flight and hotel search results were successfully retrieved and displayed with the corresponding travel information and prices.| Pass|
| 4 | Inspect the flight and hotel API requests using the Network tab in browser Developer Tools. | API requests are sent to the deployed production proxy instead of `http://localhost:3000` and return HTTP 200 responses. | The flight and hotel API request was sent to the production proxy hosted on Google Cloud Run and returned HTTP 200 OK in 2.04 seconds. | Pass |
| 5 | Perform flight and hotel searches without running a local Express proxy. | Both searches function independently of a locally running proxy. | The flight and hotel search successfully communicated with the deployed production proxy rather than localhost.| Pass |

## Overall Result

**Status:** Pass

The deployed Syncinary application successfully loaded and retrieved flight and hotel search results using the production proxy hosted on Google Cloud Run. Browser network requests confirmed that the flight and hotel search uses the deployed proxy rather than localhost.

## Issues / Bugs Found

None observed during the verified steps.

## Evidence / Notes

- The deployed application (https://syncinary.com) loaded successfully.
- Flight and hotel search results were successfully retrieved and displayed.
- Browser Developer Tools confirmed that API requests were sent to the deployed Google Cloud Run proxy rather than `http://localhost:3000`.
- The flight search API returned HTTP 200 OK.
- Screenshots of the search results and relevant network request details are attached below.

### Screenshots

![Deployed Application](shubhi_manual_test_images/webpage.jpg)

![Flight Search Results](shubhi_manual_test_images/flights.jpg)
