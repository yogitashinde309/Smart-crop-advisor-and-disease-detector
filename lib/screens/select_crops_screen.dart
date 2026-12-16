import 'package:flutter/material.dart';

import '../language_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';

class SelectCropsScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final List<Map<String, dynamic>> recommendations;

  const SelectCropsScreen({
    super.key,
    required this.languageManager,
    required this.recommendations,
  });

  @override
  State<SelectCropsScreen> createState() => _SelectCropsScreenState();
}

class _SelectCropsScreenState extends State<SelectCropsScreen> {
  final Set<int> selectedIndexes = {};

  int get _maxSelectable {
    if (widget.recommendations.isEmpty) return 0;
    return widget.recommendations.length > 3 ? 3 : widget.recommendations.length;
  }

  void _toggleSelection(int index) {
    final lang = widget.languageManager;
    final maxAllowed = _maxSelectable;
    setState(() {
      if (selectedIndexes.contains(index)) {
        selectedIndexes.remove(index);
      } else if (selectedIndexes.length < maxAllowed) {
        selectedIndexes.add(index);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              lang.getText(
                'You can select a maximum of $maxAllowed crops.',
                'तुम्ही जास्तीत जास्त $maxAllowed पिके निवडू शकता.',
              ),
            ),
          ),
        );
      }
    });
  }

  void _continueWithSelection(LanguageManager lang) {
    if (selectedIndexes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            lang.getText(
              'Please select at least 1 crop to continue.',
              'पुढे जाण्यासाठी कृपया किमान १ पीक निवडा.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final sortedIndexes = selectedIndexes.toList()..sort();
    final selectedCrops = sortedIndexes
        .map((index) => widget.recommendations[index])
        .toList();
    Navigator.pop(context, selectedCrops);
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Select Crops', 'पिके निवडा')),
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
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InfoBanner(
                    tone: BannerTone.info,
                    icon: Icons.checklist_rounded,
                    message: lang.getText(
                      'Select 1 to $_maxSelectable crops from the recommendations to allocate land on your farm.',
                      'तुमच्या शेतावर जमीन वाटपासाठी शिफारस केलेल्या पिकांमधून १ ते $_maxSelectable पिके निवडा.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        lang.getText('Recommended Crops', 'शिफारस केलेली पिके'),
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: selectedIndexes.isNotEmpty
                              ? AppColors.primaryMedium
                              : AppColors.primaryTint,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          lang.getText(
                            'Selected: ${selectedIndexes.length}/$_maxSelectable',
                            'निवडलेली: ${selectedIndexes.length}/$_maxSelectable',
                          ),
                          style: TextStyle(
                            color: selectedIndexes.isNotEmpty
                                ? Colors.white
                                : AppColors.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                itemCount: widget.recommendations.length,
                itemBuilder: (context, index) {
                  final crop = widget.recommendations[index];
                  final rawName = crop['crop']?.toString() ?? 'Unknown';
                  final probability = crop['probability'];
                  final isSelected = selectedIndexes.contains(index);

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      side: BorderSide(
                        color: isSelected
                            ? AppColors.primaryMedium
                            : AppColors.border,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    color: isSelected
                        ? AppColors.primaryTint.withValues(alpha: 0.45)
                        : AppColors.surface,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _toggleSelection(index),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Checkbox(
                              value: isSelected,
                              activeColor: AppColors.primaryMedium,
                              onChanged: (_) => _toggleSelection(index),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    lang.cropName(rawName),
                                    style: const TextStyle(
                                      fontSize: 17.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    lang.getText(
                                      'Prediction score: ${probability ?? '—'}%',
                                      'अंदाज गुण: ${probability ?? '—'}%',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              isSelected
                                  ? Icons.check_circle_rounded
                                  : Icons.eco_outlined,
                              color: isSelected
                                  ? AppColors.primaryMedium
                                  : AppColors.textSecondary,
                              size: 26,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: AppPrimaryButton(
                onPressed: widget.recommendations.isEmpty
                    ? null
                    : () => _continueWithSelection(lang),
                icon: Icons.arrow_forward_rounded,
                label: selectedIndexes.isEmpty
                    ? lang.getText('Continue', 'पुढे चला')
                    : selectedIndexes.length == 1
                        ? lang.getText(
                            'Continue with 1 crop',
                            '१ पिकासह पुढे चला',
                          )
                        : lang.getText(
                            'Continue with ${selectedIndexes.length} crops',
                            '${selectedIndexes.length} पिकांसह पुढे चला',
                          ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
