/// This app no longer uses Supabase for media storage.
///
/// The previous implementation in this file contained a Supabase URL and anon
/// key and uploaded files directly from the client. To avoid accidentally
/// relying on those credentials, the implementation has been removed.
///
/// You can safely delete this file once you confirm there are no remaining
/// imports of `SupabaseService`.
class SupabaseService {
  SupabaseService._();
}
