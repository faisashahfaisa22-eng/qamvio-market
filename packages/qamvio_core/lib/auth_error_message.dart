/// Converts Supabase Auth messages into safe, user-friendly Pashto text.
String authErrorMessage(String message) {
  final value = message.toLowerCase();

  if (value.contains('invalid login credentials') ||
      value.contains('invalid_credentials')) {
    return 'ایمیل یا پاسورډ ناسم دی.';
  }
  if (value.contains('email not confirmed') ||
      value.contains('email_not_confirmed')) {
    return 'لومړی خپل ایمیل تایید کړه، بیا Login وکړه.';
  }
  if (value.contains('already registered') ||
      value.contains('user_already_exists')) {
    return 'دا ایمیل مخکې حساب لري. Login وکړه.';
  }
  if (value.contains('rate limit') ||
      value.contains('too many requests')) {
    return 'ډېرې هڅې شوې دي. لږ انتظار وکړه او بیا هڅه وکړه.';
  }
  if (value.contains('weak password') ||
      value.contains('password should be at least')) {
    return 'قوي پاسورډ وکاروه: لږ تر لږه ۸ توري، غټ او کوچنی حرف، شمېره او نښه.';
  }

  return 'غوښتنه بشپړه نه شوه. خپل معلومات وګوره او بیا هڅه وکړه.';
}
