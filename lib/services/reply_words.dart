// lib/services/reply_words.dart
//
// Understands the short answers to "Mummy ko call kar rahi hoon".

enum ReplyKind {
  /// Nothing but yes-words.
  yes,

  /// A no-word, with no other name after it.
  no,

  /// Another name: "nahi, Mukesh ko" or "Mukesh ko call karo".
  otherName,

  /// Anything else. Treated as no.
  unclear,
}

class Reply {
  const Reply(this.kind, [this.name = '']);
  final ReplyKind kind;
  final String name;
}

class ReplyWords {
  static const _yes = {
    'haan', 'han', 'ha', 'haa', 'haanji', 'hanji', 'yes', 'yeah', 'yep',
    'ok', 'okay', 'karo', 'kardo', 'theek', 'thik', 'bilkul', 'sahi',
    'correct',
    'यस', 'येस', 'हाँजी', 'हांजी', 'हाँ', 'हां', 'हा', 'करो', 'करदो', 'ठीक', 'बिल्कुल', 'सही', 'ओके',
  };

  /// Fine beside a yes-word, but not a yes alone: "theek hai", "call karo".
  static const _besideYes = {
    'ji', 'hai', 'call', 'kar', 'do', 'please',
    'जी', 'है', 'कॉल', 'कर', 'दो',
  };

  static const _no = {
    'nahi', 'nahin', 'nahee', 'nehi', 'nhi', 'nai', 'no', 'nope', 'naa', 'na',
    'mat', 'cancel', 'rehne', 'rahne', 'ruko', 'ruk', 'rukja', 'rukiye',
    'band', 'stop', 'wait', 'badme', 'baad', 'chodo', 'chhodo', 'galat',
    'wrong', 'dont', "don't",
    'नो', 'नहीं', 'नही', 'नहि', 'ना', 'मत', 'रुको', 'रुक', 'रुकिए', 'बंद', 'रहने',
    'बाद', 'छोड़ो', 'गलत', 'कैंसल', 'कैंसिल',
  };

  /// Never part of a name.
  static const _filler = {
    'ko', 'ka', 'ki', 'ke', 'call', 'phone', 'dial', 'lagao', 'laga', 'karo',
    'kro', 'kar', 'karna', 'kardo', 'karke', 'do', 'dena', 'de', 'hai', 'tha',
    'hoon', 'raha', 'rahi', 'wo', 'woh', 'usko', 'isko', 'unko', 'mujhe',
    'mera', 'mere', 'meri', 'abhi', 'please', 'arre', 'are', 'yaar', 'mein',
    'main', 'ek', 'second', 'minute', 'the', 'to', 'toh',
    'को', 'का', 'की', 'कॉल', 'फोन', 'फ़ोन', 'करो', 'कर', 'करना', 'दो', 'देना',
    'है', 'अभी',
  };

  static List<String> _split(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[.,!?।"]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();

  static bool hasNo(String text) => _split(text).any(_no.contains);

  /// The name in a short answer such as "Sharma ko call karo", or ''.
  static String nameIn(String text) => _name(_split(text));

  static const _positions = {
    'pehla': 1, 'pahla': 1, 'pehle': 1, 'pahle': 1, 'pehli': 1, 'first': 1,
    'one': 1, 'ek': 1, '1': 1, 'पहला': 1, 'पहले': 1, 'पहली': 1, 'एक': 1,
    'doosra': 2, 'dusra': 2, 'doosre': 2, 'dusre': 2, 'doosri': 2, 'dusri': 2,
    'second': 2, 'two': 2, '2': 2, 'दूसरा': 2, 'दूसरे': 2, 'दूसरी': 2,
    'teesra': 3, 'tisra': 3, 'teesre': 3, 'tisre': 3, 'teesri': 3, 'third': 3,
    'three': 3, 'teen': 3, '3': 3, 'तीसरा': 3, 'तीसरे': 3, 'तीन': 3,
  };
  static const _besidePosition = {
    'wala', 'wale', 'wali', 'waala', 'waale', 'vala', 'vale', 'number', 'ko',
    'call', 'karo', 'kar', 'do', 'par', 'pe', 'ji', 'the',
    'वाला', 'वाले', 'वाली', 'नंबर', 'को', 'कॉल', 'करो', 'पर',
  };

  /// 1, 2 or 3 for "pehla", "doosra wala" or "teesre ko", otherwise null. Any
  /// other word, such as a name, means it is not a position.
  static int? positionIn(String text) {
    final words = _split(text).where((w) => !_besidePosition.contains(w));
    return words.length == 1 ? _positions[words.first] : null;
  }

  static Reply read(String text) {
    final words = _split(text);
    if (words.isEmpty) return const Reply(ReplyKind.unclear);

    final lastNo = words.lastIndexWhere(_no.contains);
    if (lastNo < 0 &&
        words.any(_yes.contains) &&
        words.every((w) => _yes.contains(w) || _besideYes.contains(w))) {
      return const Reply(ReplyKind.yes);
    }

    // Only "<name> ko" counts as a name. A bare "mahi" is more likely a
    // misheard "nahi", and "nahi bhai" is no request to call Amit Bhai.
    // "nahi doctor ko nahi, mukesh ko": what follows the last no counts.
    final rest = words.sublist(lastNo + 1);
    final ko = rest.indexWhere((w) => w == 'ko' || w == 'को');
    final name = ko < 0 ? '' : _name(rest.sublist(0, ko));
    if (name.isNotEmpty) return Reply(ReplyKind.otherName, name);
    return Reply(lastNo >= 0 ? ReplyKind.no : ReplyKind.unclear);
  }

  /// Drops filler from both ends, never from the middle of a name.
  static String _name(List<String> words) {
    var start = 0;
    var end = words.length;
    while (start < end && _filler.contains(words[start])) {
      start++;
    }
    while (end > start && _filler.contains(words[end - 1])) {
      end--;
    }
    return words.sublist(start, end).join(' ');
  }
}
