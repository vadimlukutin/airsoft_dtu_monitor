enum DtuSetting {
  battery(0, 1, 0, 3, false, ['Выкл.', '7,4 В', '11,1 В', '9,6 В']),
  safe(1, 2, 0, 6, false, [
    'SAFE',
    'Одиночный',
    'Бинарный',
    '3 цикла',
    '4 цикла',
    '5 циклов',
    '6 циклов',
  ]),
  semi(2, 3, 0, 5, false, [
    'Одиночный',
    'Бинарный',
    '3 цикла',
    '4 цикла',
    '5 циклов',
    '6 циклов',
  ]),
  auto(3, 4, 0, 5, false, [
    'Авто',
    'Одиночный',
    '3 цикла',
    '4 цикла',
    '5 циклов',
    '6 циклов',
  ]),
  firingInterval(5, 6, 0, 6, false, [
    'Выкл.',
    '0,5 с',
    '1 с',
    '1,5 с',
    '2 с',
    '2,5 с',
    '3 с',
  ]),
  trigger(7, 8, 0, 2, false, ['Обычный', 'Чувствительный', 'AUG']),
  selector(8, 9, 0, 1, false, ['G36', 'AK47']),
  autoLoad(9, 10, 0, 6, false, [
    '3 с',
    '2,5 с',
    '2 с',
    '1,5 с',
    '1 с',
    '0,5 с',
    'Выкл.',
  ]),
  sector(11, 12, 0, 1, false, ['Non DSG', 'DSG']),
  precocking(4, 5, 0, 255, false),
  interval(6, 7, 0, 255, false),
  braking(10, 11, 0, 255, true),
  fuse(13, 13, 15, 100, true),
  magazine(14, 16, 0, 255, false);

  const DtuSetting(
    this.readId,
    this.writeId,
    this.min,
    this.max,
    this.inverted, [
    this.options = const [],
  ]);
  final int readId;
  final int writeId;
  final int min;
  final int max;
  final bool inverted;
  final List<String> options;

  int decode(int raw) => (inverted ? 255 - raw : raw) + min;
  int encode(int value) {
    if (value < min || value > max) {
      throw RangeError.range(value, min, max);
    }
    final raw = value - min;
    return inverted ? 255 - raw : raw;
  }
}

class DtuSensors {
  const DtuSensors(this.optical, this.extended);
  final int optical;
  final int extended;

  Map<String, bool> get values => {
    for (final (index, name) in const [
      'Auto',
      'Semi',
      'Gear Sensor',
      'Trigger 4',
      'Trigger 3',
      'Trigger 2',
      'Trigger 1',
      'Trigger 0',
    ].indexed)
      name: optical & (128 >> index) != 0,
    for (var index = 1; index <= 7; index++)
      'Порт $index': extended & (1 << index) != 0,
    'Магазин': extended & 1 != 0,
  };
}
