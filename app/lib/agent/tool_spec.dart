import '../ble/device_exception.dart';

class ParamSpec {
  const ParamSpec(this.type, this.description, {this.enumValues, this.required = true});

  final String type; // 'string' | 'integer' | 'number'
  final String description;
  final List<String>? enumValues;
  final bool required;
}

typedef Args = Map<String, Object?>;
typedef ToolOutput = Map<String, Object?>;

/// One tool the model can call. Results are always JSON-able maps with an
/// explicit `ok`; device failures become `{"ok":false,"reason":...}`.
class ToolSpec {
  const ToolSpec({
    required this.name,
    required this.description,
    required this.params,
    required this.changesDevice,
    required Future<ToolOutput> Function(Args) run,
    String? Function(Args)? validate,
    String Function(Args)? confirmText,
  })  : _run = run,
        _validate = validate,
        _confirm = confirmText;

  final String name;
  final String description;
  final Map<String, ParamSpec> params;
  final bool changesDevice;
  final Future<ToolOutput> Function(Args) _run;
  final String? Function(Args)? _validate;
  final String Function(Args)? _confirm;

  /// null when the arguments are acceptable, else a short reason.
  String? validate(Args args) {
    for (final e in params.entries) {
      if (e.value.required && args[e.key] == null) return 'missing ${e.key}';
      final allowed = e.value.enumValues;
      final v = args[e.key];
      if (v != null && allowed != null && !allowed.contains(v)) return '${e.key} must be one of ${allowed.join(', ')}';
    }
    return _validate?.call(args);
  }

  String confirmText(Args args) => _confirm?.call(args) ?? 'Run $name?';

  Future<ToolOutput> run(Args args) async {
    try {
      return await _run(args);
    } on DeviceException catch (e) {
      return {'ok': false, 'reason': e.reason};
    }
  }
}

/// JSON numbers may arrive as 10 or 10.0; both are the integer 10.
int? asInt(Object? v) {
  if (v is int) return v;
  if (v is double && v == v.roundToDouble()) return v.toInt();
  return null;
}

double? asDouble(Object? v) => v is num ? v.toDouble() : null;
