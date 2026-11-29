class AssistantPersona {
  final String name;
  final String role;
  final String avatarKey;
  final String? gender;

  const AssistantPersona({
    this.name = 'سايبر',
    this.role = 'فريق الدعم',
    this.avatarKey = '',
    this.gender,
  });

  factory AssistantPersona.fromMap(Map<String, dynamic> m) => AssistantPersona(
        name: m['name']?.toString().trim().isNotEmpty == true
            ? m['name'].toString()
            : 'سايبر',
        role: m['role']?.toString() ?? 'فريق الدعم',
        avatarKey: m['avatar_key']?.toString() ?? '',
        gender: m['gender']?.toString(),
      );

  static AssistantPersona? tryParse(dynamic raw) {
    if (raw is Map) return AssistantPersona.fromMap(Map<String, dynamic>.from(raw));
    return null;
  }

  bool get isFemale {
    final g = gender?.toLowerCase();
    if (g != null) return g == 'f' || g == 'female';
    final k = avatarKey.toLowerCase();
    return k.contains('female') || RegExp(r'(^|[_\-])f([_\-]|\d|$)').hasMatch(k);
  }
}

class AssistantMessage {
  final String text;
  final bool isUser;
  final bool isError;
  final bool isVoice;

  const AssistantMessage({
    required this.text,
    required this.isUser,
    this.isError = false,
    this.isVoice = false,
  });
}

class AssistantReply {
  final String reply;
  final String? spoken;
  final String? audioUrl;
  final String? model;
  final String? transcript;
  final AssistantPersona? persona;
  final int? remainingToday;

  const AssistantReply({
    required this.reply,
    this.spoken,
    this.audioUrl,
    this.model,
    this.transcript,
    this.persona,
    this.remainingToday,
  });

  static int? _remaining(dynamic data) {
    if (data is! Map) return null;
    for (final key in const [
      'remaining_today',
      'messages_remaining',
      'remaining',
      'daily_remaining',
    ]) {
      final v = data[key];
      if (v is num) return v.toInt();
      if (v is String) {
        final p = int.tryParse(v);
        if (p != null) return p;
      }
    }
    final usage = data['usage'];
    if (usage is Map) return _remaining(usage);
    final rate = data['rate_limit'];
    if (rate is Map) return _remaining(rate);
    return null;
  }

  factory AssistantReply.fromResponse(dynamic raw, {String? transcript}) {
    final data = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final inner = data['data'] is Map
        ? Map<String, dynamic>.from(data['data'] as Map)
        : data;
    return AssistantReply(
      reply: inner['reply']?.toString() ?? '',
      spoken: inner['spoken']?.toString(),
      audioUrl: inner['audio_url']?.toString(),
      model: inner['model']?.toString(),
      transcript: transcript ?? inner['transcript']?.toString(),
      persona: AssistantPersona.tryParse(inner['persona'] ?? data['persona']),
      remainingToday: _remaining(inner) ?? _remaining(data),
    );
  }
}

class OcrResult {
  final String? amount;
  final String? ref;
  final String? name;
  final String rawText;

  const OcrResult({this.amount, this.ref, this.name, this.rawText = ''});

  bool get hasFields => amount != null || ref != null || name != null;

  factory OcrResult.fromResponse(dynamic raw) {
    final data = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final inner = data['data'] is Map
        ? Map<String, dynamic>.from(data['data'] as Map)
        : data;
    final fields = inner['fields'] is Map
        ? Map<String, dynamic>.from(inner['fields'] as Map)
        : <String, dynamic>{};
    String? pick(List<String> keys) {
      for (final k in keys) {
        final v = fields[k] ?? inner[k];
        if (v != null && v.toString().trim().isNotEmpty) {
          return v.toString().trim();
        }
      }
      return null;
    }

    return OcrResult(
      amount: pick(const ['amount', 'total']),
      ref: pick(const ['ref', 'reference', 'receipt', 'receipt_number', 'transfer_receipt_number']),
      name: pick(const ['name', 'sender_name', 'sender', 'depositor']),
      rawText: inner['raw_text']?.toString() ?? inner['text']?.toString() ?? '',
    );
  }
}

class AssistantHealth {
  final bool enabled;
  final AssistantPersona? persona;
  final int? remainingToday;

  const AssistantHealth({required this.enabled, this.persona, this.remainingToday});

  factory AssistantHealth.fromResponse(dynamic raw) {
    final data = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final inner = data['data'] is Map
        ? Map<String, dynamic>.from(data['data'] as Map)
        : data;
    final enabledFlag = inner['enabled'] ?? inner['assistant_enabled'];
    return AssistantHealth(
      enabled: enabledFlag == true || enabledFlag == 1 || enabledFlag == '1',
      persona: AssistantPersona.tryParse(inner['persona']),
      remainingToday: AssistantReply._remaining(inner),
    );
  }
}
