---
id: memos-26113-stable-api-policy
title: "Adopt Memos 26.11.3 Stable APIs Only (Exclude Preview/RC)"
category: decision
status: active
tags: [api, memos, ai]
created: "2026-12-29T17:45:40"
updated: "2026-12-29T17:45:40"
---

<!-- compiled_truth -->
Essays strictly adopts **stable Memos releases only** and does not integrate pre-release / RC APIs (such as `26.12.0-rc.x` semantic search, space reordering, or admin password lockout changes) until they ship in a stable release.

### Adopted Stable 26.11.3+ APIs
- `GET /api/instance/profile` decodes `ai_features` (`transcription`, `tag_suggestions`) into `InstanceProfileDTO`, surfaced in `AppState` and `SettingsView` without placeholder toggles.
- `POST /api/ai:suggestTags` (`AIService.SuggestTags`) powers on-demand tag suggestions in `ComposeMemoView` when `InstanceProfile.ai_features.tag_suggestions == true`.
- `DELETE /api/{name=attachments/*}` (`AttachmentService.DeleteAttachment`) is exposed on `MemosAPIProtocol` / `MemosAPIV1` / `MemosAPIClient`.
- `CreateMemo` preserves `pinned: true` on `26.11.3+`; fallback `togglePinMemo` only runs when the server response returns `pinned == false` (`26.10–26.11.2`).


## Timeline

- time: 2026-12-29T17:45:40
  kind: decision
  summary: "确立仅采纳 Memos 稳定版 API 策略并接入 26.11.3 稳定版接口"
  source: "User Directive & Memos 26.11.3 Release"
  affects: [memos-26113-stable-api-policy]

- time: 2026-12-29T17:45:40
  kind: decision
  summary: "接入 26.11.3 稳定版 ai_features、SuggestTags 与附件删除，明确不采纳 26.12 RC 预览接口"
  source: Memos 26.11.3 Release
  affects: [memos-26113-stable-api-policy]
