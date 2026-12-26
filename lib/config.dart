// Baked in at build time: flutter run --dart-define-from-file=.env.json
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
// The Mapbox public token (pk.), for the Replay screen only. Without it the Replay screen says the map can't load.
const mapboxPublicToken = String.fromEnvironment('MAPBOX_PUBLIC_TOKEN');
