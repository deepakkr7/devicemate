/// Plain-language labels for the agent's tools. The chat chip shows the label
/// first and the real tool name after it, so anyone can read what happened
/// and it stays visible that a real tool was called.
const _labels = {
  'get_device_status': '📶 Checked the device',
  'read_sensor': '🌡️ Read the sensor',
  'set_output': '💡 Switched an output',
  'list_rules': '📋 Listed the rules',
  'create_rule': '➕ Created a rule',
  'delete_rule': '🗑️ Deleted a rule',
  'get_events': '🕒 Checked recent events',
};

String toolLabel(String tool) => _labels[tool] ?? '🔧 Used a tool';

/// Chips saved before labels existed were stored as "🔧 name".
String toolNameOf(String chipText) => chipText.startsWith('🔧 ') ? chipText.substring(3) : chipText;
