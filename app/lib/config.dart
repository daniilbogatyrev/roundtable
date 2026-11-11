/// Wird beim Build übergeben:
/// flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'http://10.0.2.2:54321');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
