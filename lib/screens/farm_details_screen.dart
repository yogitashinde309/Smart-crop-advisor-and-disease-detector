import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../language_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/crop_card.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';
import 'soil_report_screen.dart';

class FarmDetailsScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final String userId;

  const FarmDetailsScreen({
    super.key,
    required this.languageManager,
    required this.userId,
  });

  @override
  State<FarmDetailsScreen> createState() => _FarmDetailsScreenState();
}

class _FarmDetailsScreenState extends State<FarmDetailsScreen> {
  final _formKey = GlobalKey<FormState>();
  final landController = TextEditingController();
  final previousCropController = TextEditingController();
  final budgetController = TextEditingController();

  bool isLoading = false;
  String water = 'Medium';
  String season = 'Kharif';
  String? selectedDistrict;
  String? selectedTaluka;

  final List<String> districts = [
    'Ahilyanagar',
    'Akola',
    'Amravati',
    'Beed',
    'Bhandara',
    'Buldhana',
    'Chandrapur',
    'Dharashiv',
    'Dhule',
    'Gadchiroli',
    'Gondia',
    'Hingoli',
    'Jalgaon',
    'Jalna',
    'Kolhapur',
    'Latur',
    'Mumbai City',
    'Mumbai Suburban',
    'Nagpur',
    'Nanded',
    'Nandurbar',
    'Nashik',
    'Palghar',
    'Parbhani',
    'Pune',
    'Raigad',
    'Ratnagiri',
    'Sangli',
    'Satara',
    'Sindhudurg',
    'Solapur',
    'Thane',
    'Wardha',
    'Washim',
    'Yavatmal',
    'Chhatrapati Sambhajinagar',
  ];

  // Configured taluka lists per district (values kept in English for backend geocoding).
  final Map<String, List<String>> talukasByDistrict = {
    'Solapur': [
      'Akkalkot',
      'Barshi',
      'Karmala',
      'Madha',
      'Malshiras',
      'Mangalwedha',
      'Mohol',
      'Pandharpur',
      'Sangole',
      'Solapur North',
      'Solapur South',
    ],
    'Sangli': [
      'Atpadi',
      'Jat',
      'Kadegaon',
      'Kavathe Mahankal',
      'Khanapur',
      'Miraj',
      'Palus',
      'Shirala',
      'Tasgaon',
      'Walwa',
    ],
    'Kolhapur': [
      'Ajra',
      'Bhudargad',
      'Chandgad',
      'Gadhinglaj',
      'Hatkanangale',
      'Kagal',
      'Karvir',
      'Panhala',
      'Radhanagari',
      'Shahuwadi',
      'Shirol',
      'Gaganbawada',
    ],
    'Pune': [
      'Ambegaon',
      'Baramati',
      'Bhor',
      'Daund',
      'Haveli',
      'Indapur',
      'Junnar',
      'Khed',
      'Maval',
      'Mulshi',
      'Pune City',
      'Purandar',
      'Shirur',
      'Velhe',
    ],
    'Satara': [
      'Jaoli',
      'Karad',
      'Khandala',
      'Khatav',
      'Koregaon',
      'Mahabaleshwar',
      'Man',
      'Patan',
      'Phaltan',
      'Satara',
      'Wai',
    ],
    'Nashik': [
      'Baglan',
      'Chandwad',
      'Deola',
      'Dindori',
      'Igatpuri',
      'Kalwan',
      'Malegaon',
      'Nandgaon',
      'Nashik',
      'Niphad',
      'Peint',
      'Sinnar',
      'Surgana',
      'Trimbakeshwar',
      'Yevla',
    ],
    'Nagpur': [
      'Hingna',
      'Kalameshwar',
      'Kamptee',
      'Katol',
      'Mauda',
      'Nagpur Rural',
      'Nagpur Urban',
      'Narkhed',
      'Parseoni',
      'Ramtek',
      'Savner',
      'Umred',
    ],
    'Latur': [
      'Ahmadpur',
      'Ausa',
      'Chakur',
      'Deoni',
      'Jalkot',
      'Latur',
      'Nilanga',
      'Renapur',
      'Shirur Anantpal',
      'Udgir',
    ],
    'Dharashiv': [
      'Bhoom',
      'Kalamb',
      'Lohara',
      'Omerga',
      'Paranda',
      'Tuljapur',
      'Washi',
    ],
    'Jalgaon': [
      'Amalner',
      'Bhadgaon',
      'Bhusawal',
      'Chalisgaon',
      'Chopda',
      'Dharangaon',
      'Erandol',
      'Jalgaon',
      'Jamner',
      'Pachora',
      'Raver',
      'Yawal',
    ],
  };

  List<String> get availableTalukas =>
      talukasByDistrict[selectedDistrict] ?? [];

  @override
  void dispose() {
    landController.dispose();
    previousCropController.dispose();
    budgetController.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final lang = widget.languageManager;
    if (!_formKey.currentState!.validate() || isLoading) return;

    setState(() => isLoading = true);

    try {
      final location = [
        selectedTaluka!,
        selectedDistrict!,
        'Maharashtra',
        'India',
      ].join(', ');

      final response = await http
          .post(
            ApiConfig.uri('/farm-details'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'userId': widget.userId,
              'location': location,
              'taluka': selectedTaluka,
              'district': selectedDistrict,
              'state': 'Maharashtra',
              'landArea': double.parse(landController.text.trim()),
              'previousCrop': previousCropController.text.trim(),
              'waterAvailability': water,
              'budget': double.parse(budgetController.text.trim()),
              'farmingSeason': season,
            }),
          )
          .timeout(const Duration(seconds: 20));

      dynamic data;
      try {
        data = jsonDecode(response.body);
      } catch (_) {
        data = <String, dynamic>{};
      }

      if (!mounted) return;

      if (response.statusCode == 200 &&
          data is Map &&
          data['success'] == true) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                SoilReportScreen(languageManager: lang, userId: widget.userId),
          ),
        );
      } else {
        final message = data is Map
            ? (data['detail'] ??
                      data['message'] ??
                      lang.getText(
                        'Could not save farm details.',
                        'शेताची माहिती सेव्ह करता आली नाही.',
                      ))
                  .toString()
            : lang.getText(
                'Could not save farm details.',
                'शेताची माहिती सेव्ह करता आली नाही.',
              );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: AppColors.danger),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            lang.getText(
              'Connection error. Please check your backend server.',
              'सर्व्हरशी कनेक्ट होता आले नाही. कृपया बॅकएंड तपासा.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Farm Details', 'शेताची माहिती')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: LanguageSwitchButton(
                languageManager: lang,
                onDarkBackground: true,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InfoBanner(
                  tone: BannerTone.info,
                  icon: Icons.location_on_outlined,
                  message: lang.getText(
                    'Step 1 of 4: Enter accurate farm location and resources for better crop matching.',
                    'टप्पा १ / ४: अचूक पीक शिफारसीसाठी शेताचे ठिकाण आणि माहिती भरा.',
                  ),
                ),
                const SizedBox(height: 16),
                InfoSectionCard(
                  title: lang.getText('Location & Land', 'ठिकाण आणि जमीन'),
                  icon: Icons.map_outlined,
                  children: [
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      menuMaxHeight: 350,
                      decoration: InputDecoration(
                        labelText: lang.getText('District', 'जिल्हा'),
                        prefixIcon: const Icon(Icons.location_city_outlined),
                      ),
                      hint: Text(
                        lang.getText('Select district', 'जिल्हा निवडा'),
                      ),
                      initialValue: selectedDistrict,
                      items: districts.map((district) {
                        return DropdownMenuItem<String>(
                          value: district,
                          child: Text(
                            lang.district(district),
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() {
                          selectedDistrict = value;
                          selectedTaluka = null;
                        });
                      },
                      validator: (value) => value == null
                          ? lang.getText(
                              'Please select a district',
                              'कृपया जिल्हा निवडा',
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      key: ValueKey(
                        '${selectedDistrict ?? ''}_${lang.isMarathi}',
                      ),
                      isExpanded: true,
                      menuMaxHeight: 350,
                      decoration: InputDecoration(
                        labelText: lang.getText('Taluka', 'तालुका'),
                        prefixIcon: const Icon(Icons.place_outlined),
                      ),
                      hint: Text(
                        selectedDistrict == null
                            ? lang.getText(
                                'Select district first',
                                'आधी जिल्हा निवडा',
                              )
                            : lang.getText('Select taluka', 'तालुका निवडा'),
                      ),
                      initialValue: selectedTaluka,
                      items: availableTalukas.map((taluka) {
                        return DropdownMenuItem<String>(
                          value: taluka,
                          child: Text(
                            lang.taluka(taluka),
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged:
                          selectedDistrict == null || availableTalukas.isEmpty
                          ? null
                          : (value) => setState(() => selectedTaluka = value),
                      validator: (value) => value == null
                          ? lang.getText(
                              'Please select a taluka',
                              'कृपया तालुका निवडा',
                            )
                          : null,
                    ),
                    if (selectedDistrict != null &&
                        availableTalukas.isEmpty) ...[
                      const SizedBox(height: 10),
                      InfoBanner(
                        tone: BannerTone.warning,
                        message: lang.getText(
                          'Taluka data is not yet available for $selectedDistrict.',
                          '${lang.district(selectedDistrict!)} जिल्ह्यासाठी तालुका माहिती सध्या उपलब्ध नाही.',
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: landController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: lang.getText(
                          'Land Area (acre)',
                          'जमीन (एकर)',
                        ),
                        hintText: lang.getText('e.g. 2.5', 'उदा. 2.5'),
                        prefixIcon: const Icon(Icons.landscape_outlined),
                      ),
                      validator: (value) {
                        final n = double.tryParse(value?.trim() ?? '');
                        if (n == null || n <= 0) {
                          return lang.getText(
                            'Enter a valid land area greater than 0',
                            'कृपया 0 पेक्षा जास्त योग्य जमीन क्षेत्र टाका',
                          );
                        }
                        return null;
                      },
                    ),
                  ],
                ),
                InfoSectionCard(
                  title: lang.getText(
                    'Crop History & Resources',
                    'पीक इतिहास आणि साधने',
                  ),
                  icon: Icons.grass_outlined,
                  children: [
                    TextFormField(
                      controller: previousCropController,
                      decoration: InputDecoration(
                        labelText: lang.getText('Previous Crop', 'मागील पीक'),
                        hintText: lang.getText(
                          'e.g. Soybean, Cotton',
                          'उदा. सोयाबीन, कापूस',
                        ),
                        prefixIcon: const Icon(Icons.grass_outlined),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? lang.getText(
                              'Please enter previous crop',
                              'कृपया मागील पीक टाका',
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      key: ValueKey('water_${lang.isMarathi}'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: lang.getText(
                          'Water Availability',
                          'पाण्याची उपलब्धता',
                        ),
                        prefixIcon: const Icon(Icons.water_drop_outlined),
                      ),
                      initialValue: water,
                      items: ['Low', 'Medium', 'High']
                          .map(
                            (v) => DropdownMenuItem(
                              value: v,
                              child: Text(lang.waterLevel(v)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => water = v);
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: budgetController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: lang.getText('Budget (₹)', 'बजेट (₹)'),
                        hintText: lang.getText('e.g. 25000', 'उदा. 25000'),
                        prefixIcon: const Icon(Icons.currency_rupee_rounded),
                      ),
                      validator: (value) {
                        final n = double.tryParse(value?.trim() ?? '');
                        if (n == null || n < 0) {
                          return lang.getText(
                            'Enter a valid budget amount',
                            'कृपया योग्य बजेट रक्कम टाका',
                          );
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      key: ValueKey('season_${lang.isMarathi}'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: lang.getText(
                          'Farming Season',
                          'शेतीचा हंगाम',
                        ),
                        prefixIcon: const Icon(Icons.calendar_month_outlined),
                      ),
                      initialValue: season,
                      items: ['Kharif', 'Rabi', 'Summer']
                          .map(
                            (v) => DropdownMenuItem(
                              value: v,
                              child: Text(lang.season(v)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => season = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AppPrimaryButton(
                  label: lang.getText('Continue to Soil Report', 'पुढे जा'),
                  icon: Icons.arrow_forward_rounded,
                  isLoading: isLoading,
                  onPressed: _continue,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
