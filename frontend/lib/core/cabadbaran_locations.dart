const cabadbaranCity = 'Cabadbaran City';
const cabadbaranProvince = 'Agusan del Norte';

const cabadbaranBarangays = <String>[
  'Del Pilar',
  'Calibunan',
  'Comagascas',
  'Katugasan',
  'Concepcion',
  'San Agustin',
  'San Jose',
  'Mabini',
  'La Union',
  'Sanghan',
  'Marang',
  'Tagmamarkay',
  'Tagongtong',
  'Tubo-Tubo',
];

String? matchCabadbaranBarangay(Object? value) {
  final normalized = value?.toString().trim().toLowerCase();
  for (final barangay in cabadbaranBarangays) {
    if (barangay.toLowerCase() == normalized) return barangay;
  }
  return null;
}
