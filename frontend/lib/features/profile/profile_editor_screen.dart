import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/cabadbaran_locations.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import 'legitimacy_proof_widgets.dart';
import 'tutor_verification_card.dart';

const _days = <String, String>{
  'mon': 'Mon',
  'tue': 'Tue',
  'wed': 'Wed',
  'thu': 'Thu',
  'fri': 'Fri',
  'sat': 'Sat',
  'sun': 'Sun',
};

const _styleOptions = <String, String>{
  'visual': 'Visual',
  'step_by_step': 'Step by step',
  'discussion': 'Discussion',
  'practice': 'Practice',
  'real_world': 'Real world',
  'structured': 'Structured',
};

const _goalOptions = <String, String>{
  'exam_prep': 'Exam prep',
  'conceptual': 'Build understanding',
  'confidence': 'Confidence',
  'homework': 'Homework',
  'skill_building': 'Skill building',
  'grades': 'Improve grades',
};

class ProfileEditorScreen extends ConsumerStatefulWidget {
  const ProfileEditorScreen({this.onboarding = false, super.key});

  final bool onboarding;

  @override
  ConsumerState<ProfileEditorScreen> createState() =>
      _ProfileEditorScreenState();
}

class _ProfileEditorScreenState extends ConsumerState<ProfileEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _middleName = TextEditingController();
  final _lastName = TextEditingController();
  final _bio = TextEditingController();
  final _headline = TextEditingController();
  final _phone = TextEditingController();
  final _addressLine = TextEditingController();
  final _province = TextEditingController();
  final _postalCode = TextEditingController();
  final _school = TextEditingController();
  final _gradeLevel = TextEditingController();
  final _course = TextEditingController();
  final _education = TextEditingController();
  final _experienceYears = TextEditingController();
  final _rate = TextEditingController();
  final _budgetMin = TextEditingController();
  final _budgetMax = TextEditingController();
  final _subjectSearch = TextEditingController();
  final _picker = ImagePicker();

  bool _loading = true;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _error;
  String? _photoUrl;
  String? _barangay;
  String _format = 'both';
  String _gender = 'prefer_not_to_say';
  bool _showPhone = false;
  bool _showAddress = false;
  String _profileRole = 'student';
  List<Map<String, dynamic>> _subjects = const [];
  List<Map<String, dynamic>> _subjectResults = const [];
  List<Map<String, dynamic>> _levels = const [];
  List<_AvailabilitySlot> _slots = [];
  final Map<String, String> _selectedSubjects = {};
  final Set<String> _styleTags = {};
  final Set<String> _goalTags = {};
  List<Map<String, dynamic>> _legitimacyProofs = const [];

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _firstName.dispose();
    _middleName.dispose();
    _lastName.dispose();
    _bio.dispose();
    _headline.dispose();
    _phone.dispose();
    _addressLine.dispose();
    _province.dispose();
    _postalCode.dispose();
    _school.dispose();
    _gradeLevel.dispose();
    _course.dispose();
    _education.dispose();
    _experienceYears.dispose();
    _rate.dispose();
    _budgetMin.dispose();
    _budgetMax.dispose();
    _subjectSearch.dispose();
    for (final slot in _slots) {
      slot.dispose();
    }
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final api = ref.read(apiClientProvider);
      final responses = await Future.wait([
        api.get('/api/me/profile'),
        api.get('/api/subjects'),
        api.get('/api/levels'),
      ]);
      final rawProfile = responses[0]['profile'];
      final profile = rawProfile is Map
          ? {
              for (final entry in rawProfile.entries)
                entry.key.toString(): entry.value,
            }
          : <String, dynamic>{};
      _profileRole =
          profile['role']?.toString() ??
          ref.read(authControllerProvider).user?.role ??
          'student';
      _firstName.text = profile['firstName']?.toString() ?? '';
      _middleName.text = profile['middleName']?.toString() ?? '';
      _lastName.text = profile['lastName']?.toString() ?? '';
      _bio.text = profile['bio']?.toString() ?? '';
      _headline.text = profile['headline']?.toString() ?? '';
      _phone.text = profile['phone']?.toString() ?? '';
      _addressLine.text = profile['addressLine']?.toString() ?? '';
      _province.text = profile['province']?.toString() ?? '';
      _postalCode.text = profile['postalCode']?.toString() ?? '';
      _school.text = profile['school']?.toString() ?? '';
      _gradeLevel.text = profile['gradeLevel']?.toString() ?? '';
      _course.text = profile['course']?.toString() ?? '';
      _education.text = profile['education']?.toString() ?? '';
      final experience = profile['experienceYears'];
      if (experience != null) _experienceYears.text = experience.toString();
      _gender = profile['gender']?.toString() ?? 'prefer_not_to_say';
      _showPhone = profile['showPhone'] == true;
      _showAddress = profile['showAddress'] == true;
      final area = profile['area'];
      if (area is Map) {
        _barangay = matchCabadbaranBarangay(area['barangay']);
      }
      _photoUrl = profile['photoUrl']?.toString();
      _format = profile['format']?.toString() ?? 'both';
      final cents = profile['rateCentavos'];
      if (cents is num) _rate.text = (cents / 100).toStringAsFixed(0);
      final min = profile['budgetMinCentavos'];
      final max = profile['budgetMaxCentavos'];
      if (min is num) _budgetMin.text = (min / 100).toStringAsFixed(0);
      if (max is num) _budgetMax.text = (max / 100).toStringAsFixed(0);
      _selectedSubjects.clear();
      final profileSubjects = profile['subjects'];
      if (profileSubjects is List) {
        for (final item in profileSubjects) {
          if (item is Map && item['id'] != null && item['level'] != null) {
            _selectedSubjects[item['id'].toString()] = item['level'].toString();
          }
        }
      }
      _styleTags
        ..clear()
        ..addAll(_stringList(profile['styleTags']));
      _goalTags
        ..clear()
        ..addAll(_stringList(profile['goalTags']));
      _legitimacyProofs = parseLegitimacyProofs(profile['legitimacyProofs']);
      _subjects = _mapList(responses[1]['subjects']);
      _subjectResults = _subjects;
      _levels = _mapList(responses[2]['levels']);
      final rawSlots = profile['availability'];
      if (rawSlots is List) {
        _slots = [
          for (final item in rawSlots)
            if (item is Map)
              _AvailabilitySlot(
                item['day']?.toString() ?? 'mon',
                item['start']?.toString() ?? '18:00',
                item['end']?.toString() ?? '20:00',
              ),
        ];
      }
      if (_slots.isEmpty) _slots = [_AvailabilitySlot('tue', '18:00', '20:00')];
      if (mounted) setState(() => _loading = false);
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    }
  }

  Future<void> _searchSubjects(String query) async {
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/subjects', queryParameters: {'q': query.trim()});
      if (!mounted) return;
      setState(() => _subjectResults = _mapList(response['subjects']));
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _save() async {
    if (!await _validateAndReveal(_formKey)) return;
    if (_selectedSubjects.isEmpty) {
      setState(() => _error = 'Choose at least one subject.');
      return;
    }
    if (_slots.isEmpty) {
      setState(() => _error = 'Add at least one availability time.');
      return;
    }
    if (_goalTags.isEmpty || _styleTags.isEmpty) {
      setState(() => _error = 'Choose a learning goal and a learning style.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final body = <String, Object?>{
      'firstName': _firstName.text.trim(),
      'middleName': _middleName.text.trim(),
      'lastName': _lastName.text.trim(),
      'headline': _headline.text.trim(),
      'bio': _bio.text.trim(),
      'gender': _gender,
      'phone': _phone.text.trim(),
      'addressLine': _addressLine.text.trim(),
      'province': _province.text.trim(),
      'postalCode': _postalCode.text.trim(),
      'school': _school.text.trim(),
      'gradeLevel': _gradeLevel.text.trim(),
      'course': _course.text.trim(),
      'education': _education.text.trim(),
      'experienceYears': int.tryParse(_experienceYears.text.trim()),
      'showPhone': _showPhone,
      'showAddress': _showAddress,
      'format': _format,
      'area': {'barangay': _barangay, 'city': cabadbaranCity},
      'subjects': [
        for (final entry in _selectedSubjects.entries)
          {'id': entry.key, 'level': entry.value},
      ],
      'styleTags': _styleTags.toList(),
      'goalTags': _goalTags.toList(),
      'availability': [for (final slot in _slots) slot.toJson()],
      'onboardingStep': 8,
      if (_profileRole == 'tutor') 'rateCentavos': _toCentavos(_rate.text),
      if (_profileRole == 'student') ...{
        'budgetMinCentavos': _toCentavos(_budgetMin.text),
        'budgetMaxCentavos': _toCentavos(_budgetMax.text),
      },
      if (widget.onboarding) 'onboardingCompleted': true,
    };
    try {
      await ref.read(apiClientProvider).patch('/api/me/profile', data: body);
      if (widget.onboarding) {
        await ref.read(authControllerProvider.notifier).reloadProfileState();
        await ref.read(authControllerProvider.notifier).completeOnboarding();
        if (mounted) context.go('/app');
      } else if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile saved.')));
        context.go('/app/profile');
      }
    } on ApiFailure catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _choosePhoto() async {
    setState(() {
      _uploadingPhoto = true;
      _error = null;
    });
    try {
      final image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1400,
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        if (mounted) {
          setState(() => _error = 'Choose an image that is 10 MB or smaller.');
        }
        return;
      }
      final response = await ref
          .read(apiClientProvider)
          .uploadPhoto(bytes: bytes, fileName: image.name);
      if (mounted) {
        final photoUrl = response['photoUrl']?.toString();
        if (photoUrl != null && photoUrl.isNotEmpty) {
          setState(() => _photoUrl = photoUrl);
          ref
              .read(authControllerProvider.notifier)
              .updateProfilePhoto(photoUrl);
        }
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: widget.onboarding ? 'Set up your profile' : 'Edit profile',
      subtitle: widget.onboarding
          ? 'Share what you need and when you are available.'
          : 'Keep your learning profile up to date.',
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _subjects.isEmpty
          ? AppError(_error!, onRetry: _loadProfile)
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1020),
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(
                      MediaQuery.sizeOf(context).width < 700 ? 16 : 24,
                    ),
                    child: Form(
                      key: _formKey,
                      child: ListView(
                        children: [
                          if (!widget.onboarding)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => context.go('/app/profile'),
                                icon: const Icon(Icons.arrow_back),
                                label: const Text('Back to profile'),
                              ),
                            ),
                          if (_error != null) _ErrorBox(_error!),
                          _photoPicker(),
                          if (_profileRole == 'tutor' &&
                              !widget.onboarding) ...[
                            const SizedBox(height: 18),
                            const TutorVerificationCard(),
                          ],
                          if (_profileRole == 'tutor') ...[
                            const SizedBox(height: 18),
                            LegitimacyProofEditorCard(
                              proofs: _legitimacyProofs,
                              onChanged: (proofs) =>
                                  setState(() => _legitimacyProofs = proofs),
                            ),
                          ],
                          const SizedBox(height: 18),
                          const SectionHeading('About you'),
                          _responsiveFields([
                            TextFormField(
                              controller: _firstName,
                              decoration: const InputDecoration(
                                labelText: 'First name',
                              ),
                              validator: _requiredValidator,
                            ),
                            TextFormField(
                              controller: _lastName,
                              decoration: const InputDecoration(
                                labelText: 'Last name',
                              ),
                              validator: _requiredValidator,
                            ),
                          ]),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _middleName,
                            decoration: const InputDecoration(
                              labelText: 'Middle name (optional)',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _headline,
                            maxLength: 120,
                            decoration: const InputDecoration(
                              labelText: 'Headline',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _bio,
                            minLines: 3,
                            maxLines: 5,
                            maxLength: 600,
                            decoration: const InputDecoration(
                              labelText: 'Short bio',
                            ),
                            validator: (value) =>
                                (value?.trim().length ?? 0) < 10
                                ? 'Write at least 10 characters.'
                                : null,
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _gender,
                            decoration: const InputDecoration(
                              labelText: 'Gender',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'female',
                                child: Text('Female'),
                              ),
                              DropdownMenuItem(
                                value: 'male',
                                child: Text('Male'),
                              ),
                              DropdownMenuItem(
                                value: 'other',
                                child: Text('Other'),
                              ),
                              DropdownMenuItem(
                                value: 'prefer_not_to_say',
                                child: Text('Prefer not to say'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _gender = value ?? _gender),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _phone,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Phone',
                            ),
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _showPhone,
                            onChanged: (value) =>
                                setState(() => _showPhone = value ?? false),
                            title: const Text(
                              'Show my phone to accepted matches',
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                          ),
                          TextFormField(
                            controller: _addressLine,
                            decoration: const InputDecoration(
                              labelText: 'Street address (private)',
                            ),
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _showAddress,
                            onChanged: (value) =>
                                setState(() => _showAddress = value ?? false),
                            title: const Text(
                              'Show my address to accepted matches',
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                          ),
                          TextFormField(
                            controller: _province,
                            decoration: const InputDecoration(
                              labelText: 'Province',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _postalCode,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Postal code',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _school,
                            decoration: const InputDecoration(
                              labelText: 'School or institution',
                            ),
                          ),
                          const SizedBox(height: 12),
                          _responsiveFields([
                            TextFormField(
                              controller: _gradeLevel,
                              decoration: const InputDecoration(
                                labelText: 'Grade or level',
                              ),
                            ),
                            TextFormField(
                              controller: _course,
                              decoration: const InputDecoration(
                                labelText: 'Course or subject',
                              ),
                            ),
                          ]),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _education,
                            decoration: const InputDecoration(
                              labelText: 'Education (optional)',
                            ),
                          ),
                          if (_profileRole == 'tutor') ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _experienceYears,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Years of experience',
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _barangay,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Barangay',
                            ),
                            items: [
                              for (final barangay in cabadbaranBarangays)
                                DropdownMenuItem(
                                  value: barangay,
                                  child: Text(barangay),
                                ),
                            ],
                            validator: (value) => value == null
                                ? 'Choose a barangay in Cabadbaran City.'
                                : null,
                            onChanged: (value) =>
                                setState(() => _barangay = value),
                          ),
                          const SizedBox(height: 12),
                          InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'City / province',
                            ),
                            child: Text('$cabadbaranCity, $cabadbaranProvince'),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _format,
                            decoration: const InputDecoration(
                              labelText: 'Session format',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'online',
                                child: Text('Online'),
                              ),
                              DropdownMenuItem(
                                value: 'in_person',
                                child: Text('In person'),
                              ),
                              DropdownMenuItem(
                                value: 'both',
                                child: Text('Both'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _format = value ?? _format),
                          ),
                          const SizedBox(height: 20),
                          const SectionHeading('Subjects and level'),
                          TextField(
                            controller: _subjectSearch,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              labelText: 'Find a subject',
                              suffixIcon: IconButton(
                                onPressed: () =>
                                    _searchSubjects(_subjectSearch.text),
                                icon: const Icon(Icons.search),
                              ),
                            ),
                            onSubmitted: _searchSubjects,
                          ),
                          const SizedBox(height: 10),
                          if (_subjectResults.isEmpty)
                            const Text('No matching subjects.')
                          else
                            ..._subjectResults.map(_subjectTile),
                          const SizedBox(height: 18),
                          const SectionHeading('Learning style'),
                          _tagSelector(_styleOptions, _styleTags),
                          const SizedBox(height: 18),
                          const SectionHeading('Learning goal'),
                          _tagSelector(_goalOptions, _goalTags),
                          const SizedBox(height: 18),
                          const SectionHeading('Availability'),
                          for (var index = 0; index < _slots.length; index++)
                            _availabilityRow(index),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => setState(
                                () => _slots.add(
                                  _AvailabilitySlot('mon', '18:00', '20:00'),
                                ),
                              ),
                              icon: const Icon(Icons.add),
                              label: const Text('Add a time'),
                            ),
                          ),
                          const SizedBox(height: 18),
                          if (_profileRole == 'tutor') ...[
                            const SectionHeading('Hourly rate'),
                            TextFormField(
                              controller: _rate,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Rate in PHP per hour',
                              ),
                              validator: _moneyValidator,
                            ),
                          ] else ...[
                            const SectionHeading('Budget per hour'),
                            _responsiveFields([
                              TextFormField(
                                controller: _budgetMin,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Minimum PHP',
                                ),
                                validator: _moneyValidator,
                              ),
                              TextFormField(
                                controller: _budgetMax,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Maximum PHP',
                                ),
                                validator: _moneyValidator,
                              ),
                            ]),
                          ],
                          const SizedBox(height: 22),
                          BusyButton(
                            label: widget.onboarding
                                ? 'Finish setup'
                                : 'Save changes',
                            busy: _saving,
                            onPressed: _save,
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _photoPicker() {
    final imageUrl = _photoUrl;
    final avatar = CircleAvatar(
      radius: 34,
      backgroundColor: context.appPalette.creamBorder,
      backgroundImage: imageUrl == null || imageUrl.isEmpty
          ? null
          : NetworkImage(ref.read(apiClientProvider).resolveMediaUrl(imageUrl)),
      onBackgroundImageError: imageUrl == null || imageUrl.isEmpty
          ? null
          : (_, _) {},
      child: imageUrl == null || imageUrl.isEmpty
          ? const Icon(Icons.person_outline, size: 32)
          : null,
    );
    final picker = OutlinedButton.icon(
      onPressed: _uploadingPhoto ? null : _choosePhoto,
      icon: _uploadingPhoto
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.add_a_photo_outlined),
      label: const Text('Add a profile photo'),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 420
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(alignment: Alignment.centerLeft, child: avatar),
                const SizedBox(height: 10),
                picker,
              ],
            )
          : Row(
              children: [
                avatar,
                const SizedBox(width: 14),
                Expanded(child: picker),
              ],
            ),
    );
  }

  Widget _responsiveFields(List<Widget> fields) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 560) {
        return Column(
          children: [
            for (var index = 0; index < fields.length; index++) ...[
              if (index > 0) const SizedBox(height: 12),
              fields[index],
            ],
          ],
        );
      }
      return Row(
        children: [
          for (var index = 0; index < fields.length; index++) ...[
            if (index > 0) const SizedBox(width: 8),
            Expanded(child: fields[index]),
          ],
        ],
      );
    },
  );

  Widget _subjectTile(Map<String, dynamic> subject) {
    final id = subject['id']?.toString() ?? '';
    final name = subject['name']?.toString() ?? id;
    final selected = _selectedSubjects.containsKey(id);
    final level =
        _selectedSubjects[id] ??
        (_levels.isNotEmpty ? _levels.first['id']?.toString() : 'high_school')!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          children: [
            Checkbox(
              value: selected,
              onChanged: (value) => setState(() {
                if (value == true) {
                  _selectedSubjects[id] = level;
                } else {
                  _selectedSubjects.remove(id);
                }
              }),
            ),
            Expanded(child: Text(name)),
            if (selected)
              DropdownButton<String>(
                value: level,
                underline: const SizedBox.shrink(),
                items: [
                  for (final item in _levels)
                    DropdownMenuItem(
                      value: item['id']?.toString(),
                      child: Text(item['label']?.toString() ?? ''),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedSubjects[id] = value);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _tagSelector(Map<String, String> options, Set<String> selected) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final entry in options.entries)
          FilterChip(
            label: Text(entry.value),
            selected: selected.contains(entry.key),
            onSelected: (value) => setState(() {
              if (value) {
                selected.add(entry.key);
              } else {
                selected.remove(entry.key);
              }
            }),
          ),
      ],
    );
  }

  Widget _availabilityRow(int index) {
    final slot = _slots[index];
    final dayField = DropdownButtonFormField<String>(
      initialValue: slot.day,
      decoration: const InputDecoration(labelText: 'Day'),
      items: [
        for (final entry in _days.entries)
          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: (value) => setState(() => slot.day = value ?? slot.day),
    );
    final removeButton = IconButton(
      onPressed: _slots.length == 1
          ? null
          : () => setState(() {
              _slots.removeAt(index).dispose();
            }),
      icon: const Icon(Icons.remove_circle_outline),
      tooltip: 'Remove time',
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 560
            ? Column(
                children: [
                  dayField,
                  Row(
                    children: [
                      Expanded(child: _timeField(slot.start, 'Start')),
                      const SizedBox(width: 8),
                      Expanded(child: _timeField(slot.end, 'End')),
                      removeButton,
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(flex: 2, child: dayField),
                  const SizedBox(width: 8),
                  Expanded(child: _timeField(slot.start, 'Start')),
                  const SizedBox(width: 8),
                  Expanded(child: _timeField(slot.end, 'End')),
                  removeButton,
                ],
              ),
      ),
    );
  }

  Widget _timeField(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      readOnly: true,
      decoration: InputDecoration(labelText: label),
      onTap: () async {
        final pieces = controller.text.split(':');
        final initial = TimeOfDay(
          hour: int.tryParse(pieces.first) ?? 18,
          minute: int.tryParse(pieces.length > 1 ? pieces[1] : '0') ?? 0,
        );
        final selected = await showTimePicker(
          context: context,
          initialTime: initial,
        );
        if (selected == null) return;
        controller.text =
            '${selected.hour.toString().padLeft(2, '0')}:'
            '${selected.minute.toString().padLeft(2, '0')}';
        setState(() {});
      },
    );
  }
}

class _AvailabilitySlot {
  _AvailabilitySlot(this.day, String startValue, String endValue)
    : start = TextEditingController(text: startValue),
      end = TextEditingController(text: endValue);

  String day;
  final TextEditingController start;
  final TextEditingController end;

  Map<String, String> toJson() => {
    'day': day,
    'start': start.text,
    'end': end.text,
  };

  void dispose() {
    start.dispose();
    end.dispose();
  }
}

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map)
        {for (final entry in item.entries) entry.key.toString(): entry.value},
  ];
}

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return [for (final item in value) item.toString()];
}

int? _toCentavos(String value) {
  final pesos = num.tryParse(value);
  return pesos == null ? null : (pesos * 100).round();
}

String? _requiredValidator(String? value) =>
    value == null || value.trim().isEmpty ? 'This field is required.' : null;

Future<bool> _validateAndReveal(GlobalKey<FormState> formKey) async {
  final invalidFields = formKey.currentState!.validateGranularly();
  if (invalidFields.isEmpty) return true;

  await Scrollable.ensureVisible(
    invalidFields.first.context,
    duration: const Duration(milliseconds: 250),
    alignment: 0.2,
  );
  return false;
}

String? _moneyValidator(String? value) {
  final amount = num.tryParse(value ?? '');
  if (amount == null || amount <= 0) return 'Enter an amount above zero.';
  return null;
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appPalette.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(message, style: TextStyle(color: context.appPalette.error)),
    );
  }
}
