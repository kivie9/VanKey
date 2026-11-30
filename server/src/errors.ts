// Mã lỗi API (trường `error` trong JSON trả về). Client so khớp theo mã này, không theo câu chữ:
//   bản web import thẳng file này; app Dart giữ bản sao ở `app/lib/core/sync/cloudflare_sync.dart` (ApiErrorCode),
//   có test đối chiếu ở `app/test/core/sync/api_error_code_test.dart`.
// Chỉ thêm mã mới, không đổi tên mã cũ: app đã phát hành vẫn so theo tên cũ.
export const ErrorCode = {
  badRequest: 'bad_request',
  badUsername: 'bad_username',
  conflict: 'conflict',
  exists: 'exists',
  forbidden: 'forbidden',
  full: 'full',
  internal: 'internal',
  invalidCredentials: 'invalid_credentials',
  invalidRefresh: 'invalid_refresh',
  keyEpoch: 'key_epoch',
  locked: 'locked',
  misconfigured: 'misconfigured',
  noVault: 'no_vault',
  notFound: 'not_found',
  preconditionRequired: 'precondition_required',
  quota: 'quota',
  revoked: 'revoked',
  termsRequired: 'terms_required',
  tooLarge: 'too_large',
  unauthorized: 'unauthorized',
  upgradeRequired: 'upgrade_required',
  wrongPassword: 'wrong_password',
} as const;

export type ErrorCode = (typeof ErrorCode)[keyof typeof ErrorCode];
