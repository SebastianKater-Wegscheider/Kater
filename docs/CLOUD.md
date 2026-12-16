# Cloud storage access review

14 December 2026 · G1, G2 and G5

The target platforms for every row are iOS, iPadOS, macOS and tvOS. Each row distinguishes a documented API or SDK from access actually available to Kater. None of the nine G5 providers below has a configured Kater client, a test account or verified end-to-end playback on any target. The tests used local files and an HTTP fixture. No provider registration or provision of personal data took place.

## Provider evaluation

| Provider | API and terms evidence | Platform decision and missing verification |
| --- | --- | --- |
| Box | The [file download endpoint](https://developer.box.com/reference/get-files-id-content) documents byte ranges. Review the [platform terms](https://www.box.com/legal/product-terms) for the applicable account before implementing downloads. | Candidate for all four targets. A test tenant and client are missing. Check folder grants and the signed redirect path without forwarding the bearer token. |
| pCloud | [getfilelink](https://docs.pcloud.com/methods/streaming/getfilelink.html) returns a time-limited location. [App registration](https://docs.pcloud.com/my_apps/) and [service terms](https://www.pcloud.com/terms_and_conditions) need review for the intended distribution. | Candidate for all four targets. Verify account region, range reads and link refresh mid-seek with a registered app. |
| MEGA | The [C++ SDK](https://github.com/meganz/sdk) and [iOS app](https://github.com/meganz/iOS) provide implementation references. Verify the SDK licence, dependencies and API terms separately before linking. | Evaluate iOS and iPadOS first. No build, account, stream decryption, cancellation, Mac or TV validation. |
| Yandex Disk | The [Disk REST API](https://yandex.com/dev/disk/rest/) documents OAuth. Review the [service terms](https://yandex.com/legal/disk_termsofuse/en/) and client registration requirements. | Candidate for all four targets. Test least-privilege folder access, expiring links and revocation. No registered client. |
| Aliyun Drive | The [developer portal](https://www.alipan.com/developer/f) and [service agreement](https://www.alipan.com/protocol/service) are entry points. Approval for third-party media playback and downloads is unverified. | All four platforms pending. Obtain the permitted app type and scopes before testing a user library. |
| Baidu NetDisk | The [developer portal](https://pan.baidu.com/union/) could not be verified in this review. Read access, application eligibility, streaming rights and terms remain unknown. | All four platforms pending. No verified endpoints or approved credentials. |
| 115 Drive | The [developer portal](https://open.115.com/) exposes a [registration agreement](https://open.115.com/register/agreement). Its text was unavailable to this review. | All four platforms pending. Verify personal and distributed app rights, TV pairing and stream limits with approved access. |
| 123 Drive | The [open platform](https://www.123pan.com/Open/) required interactive verification. The [membership agreement](https://www.123pan.com/MemberAgreement/) alone does not establish API access. | All four platforms pending. Confirm quotas, playable URLs and rights to retain offline copies. |
| GuangYaPan | Current [Infuse release notes](https://firecore.com/releases) show a third-party integration. No authoritative API contract, app registration or redistribution terms for Kater were verified. | All four platforms pending. Obtain official integration documentation before testing. |

## File interface acceptance

1. Authorise a test account via the provider's browser flow on Mac and mobile or a supported device flow on TV. Reject state mismatches and handle cancellation. Store credentials in the selected profile's Keychain space.
2. Enumerate at least two pages. Preserve the remote file ID on rename, distinguish identical names, and request only the fields required for display and access.
3. Exercise [FileSource](../Sources/MediaCore/FileSource.swift) with forward and backward seeks, an ignored range, expiration during a read and a changed file during resume. The generic HTTP implementation rejects redirects across origins. A provider with signed delivery hosts requires explicit, credential-free handling.
4. Save an offline copy only when the provider and account permit it. Test interrupted transfers, insufficient space, changed revision, sign-out and revoked grants. Keep temporary URLs out of persistent metadata and diagnostic logs.
5. Run the same tests independently on each target, including relaunch and a second profile. Record the provider version, date, scopes, applicable terms and observed limits.

The [service checklist](CANDIDATE.md#cloud-storage) remains open for implementation and real-account acceptance. Google Drive, OneDrive and Dropbox retain priority under G2.
