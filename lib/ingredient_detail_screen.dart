import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';

import 'app_theme.dart';

import 'models/analysis_models.dart';

class IngredientDetailScreen extends StatelessWidget {
  final IngredientAnalysis ingredient;

  const IngredientDetailScreen({
    super.key,
    required this.ingredient,
  });

  @override
  Widget build(BuildContext context) {
    final badgeColor = _badgeColor(ingredient.safetyLabel);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          ingredient.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: ListView(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: badgeColor.withOpacity(0.15),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                 Icon(
                    _badgeIcon(ingredient.safetyLabel),
                    color: badgeColor,
                    size: 30,
                  ),

                  const SizedBox(width: 10),

                  Expanded(

                    child: Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        Text(
                          ingredient.safetyLabel.toUpperCase(),
                          style: TextStyle(
                            color: badgeColor,
                            fontWeight: FontWeight.w700,
                            fontSize: 20,
                            letterSpacing: 0.5,
                          ),
                        ),

                        const SizedBox(height: 4),

                        Text(
                          _summaryForLabel(
                            ingredient.safetyLabel,
                          ),
                          style: const TextStyle(
                            color: Colors.black54,
                            height: 1.4,
                          ),
                        ),

                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _InfoCard(
              title: 'Description',
              content: ingredient.description,
            ),
           _InfoCard(
              title: 'Functions',
              content: ingredient.functions,
            ),
            _ChipSection(
              title: "Benefits",
              value: ingredient.benefits,
            ),
            _ChipSection(
              title: "Categories",
              value: ingredient.categories,
            ),
            _ListChipSection(
              title: "Good For",
              items: ingredient.goodFor,
            ),
            _ListChipSection(
              title: "Avoid For",
              items: ingredient.avoidFor,
            ),
            _InfoCard(
              title: "Potential Concerns",
              content: ingredient.concerns,
            ),
            /* _InfoCard(
              title: "Safety Comment",
              content: ingredient.safetyComment,
            ), */
          
            _ListChipSection(
              title: "Data Sources",
              items: ingredient.dataSources,
            ),
            
          ],
        ),
      ),
    );
  }

  Color _badgeColor(String label) =>
      AppTheme.forIngredientLabel(label);

  String _summaryForLabel(String label) {
      switch (label.toLowerCase()) {
        case 'safe':
          return 'This ingredient is generally considered safe for cosmetic use.';

        case 'caution':
          return 'This ingredient should be used with caution depending on concentration and skin type.';

        case 'unsafe':
          return 'This ingredient may pose safety concerns and should be avoided whenever possible.';

        default:
          return 'Limited safety information is available.';
      }
    }
}

IconData _badgeIcon(String label) {
  switch (label.toLowerCase()) {
    case 'safe':
      return Icons.check_circle_rounded;

    case 'caution':
      return Icons.warning_amber_rounded;

    case 'unsafe':
      return Icons.cancel_rounded;

    default:
      return Icons.help_outline_rounded;
  }
}

class _InfoCard extends StatefulWidget {
  final String title;
  final String content;

  const _InfoCard({
    required this.title,
    required this.content,
  });

  @override
  State<_InfoCard> createState() => _InfoCardState();
}

  class _InfoCardState extends State<_InfoCard> {

    bool expanded = false;

    @override
    Widget build(BuildContext context) {

      if (widget.content.trim().isEmpty) {
        return const SizedBox.shrink();
      }

      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            Text(
              widget.title,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),

            const SizedBox(height: 8),

            Text(
              widget.content,
              maxLines: expanded ? null : 5,
              overflow:
                  expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              textAlign: TextAlign.justify,
              style: const TextStyle(height: 1.45),
            ),

            if (widget.content.length > 250)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    setState(() {
                      expanded = !expanded;
                    });
                  },
                  child: Text(
                    expanded ? "Show Less" : "Read More",
                  ),
                ),
              ),
          ],
        ),
      );
    }
  }

class _ChipSection extends StatelessWidget {

  final String title;

  final String value;

  const _ChipSection({
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {

    if (value.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    final items = value
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.line),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items
                .map(
                  (e) => Chip(
                    backgroundColor: AppTheme.surface,
                    side: BorderSide(
                      color: AppTheme.line,
                    ),
                    label: Text(e),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _ListChipSection extends StatelessWidget {

  final String title;

  final List<String> items;

  const _ListChipSection({
    required this.title,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {

    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    final bool isGoodFor = title == "Good For";
    final bool isAvoidFor = title == "Avoid For";

    return Container(
      margin: const EdgeInsets.only(bottom: 14),

      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.line),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items.map((e) {
              return Chip(
                backgroundColor: isGoodFor
                    ? Colors.green.shade50
                    : isAvoidFor
                        ? Colors.red.shade50
                        : AppTheme.surface,

                side: BorderSide(
                  color: isGoodFor
                      ? Colors.green.shade300
                      : isAvoidFor
                          ? Colors.red.shade300
                          : AppTheme.line,
                ),

                label: Text(
                  e,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: isGoodFor
                        ? Colors.green.shade800
                        : isAvoidFor
                            ? Colors.red.shade800
                            : Colors.black87,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}