/// Suggests a correction for common email-provider typos ("gmial.com",
/// "gmail.con", "hotmial.com"). Returns null when the address looks fine or
/// nothing close is known. Only a hint: the user decides.
String? suggestEmailFix(String raw) {
  final email = raw.trim().toLowerCase();
  final at = email.lastIndexOf('@');
  if (at <= 0 || at == email.length - 1) return null;
  final local = email.substring(0, at);
  final domain = email.substring(at + 1);
  if (domain.length < 4 || _common.contains(domain)) return null;

  String? best;
  var bestDistance = 3;
  for (final candidate in _common) {
    final d = _distance(domain, candidate);
    if (d < bestDistance) {
      best = candidate;
      bestDistance = d;
    }
  }
  return best == null ? null : '$local@$best';
}

const _common = {
  'gmail.com',
  'googlemail.com',
  'yahoo.com',
  'yahoo.co.in',
  'yahoo.in',
  'ymail.com',
  'outlook.com',
  'outlook.in',
  'hotmail.com',
  'live.com',
  'msn.com',
  'icloud.com',
  'me.com',
  'aol.com',
  'proton.me',
  'protonmail.com',
  'zoho.com',
  'zohomail.in',
  'rediffmail.com',
  'gmx.com',
  'mail.com',
  'yandex.com',
};

/// Optimal string alignment distance (edits incl. adjacent swaps).
int _distance(String a, String b) {
  if ((a.length - b.length).abs() > 2) return 99;
  final d = List.generate(a.length + 1, (i) => List<int>.filled(b.length + 1, 0));
  for (var i = 0; i <= a.length; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= b.length; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var v = [d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost].reduce((x, y) => x < y ? x : y);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        v = v < d[i - 2][j - 2] + 1 ? v : d[i - 2][j - 2] + 1;
      }
      d[i][j] = v;
    }
  }
  return d[a.length][b.length];
}
