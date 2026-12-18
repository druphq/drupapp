import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:drup/utils/extension.dart';

class ReviewsScreen extends ConsumerWidget {
  const ReviewsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // TODO: Replace with actual reviews data from provider
    final reviews = <Map<String, dynamic>>[];
    final averageRating = 4.5;
    final totalReviews = 0;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Reviews',
          style: TextStyles.t1.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: Column(
        children: [
          // Rating Summary
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
            ),
            child: Column(
              children: [
                // Average Rating
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      averageRating.toStringAsFixed(1),
                      style: TextStyles.t1.copyWith(
                        fontSize: 48,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Gap(8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: List.generate(
                            5,
                            (index) => Icon(
                              index < averageRating.floor()
                                  ? Icons.star
                                  : index < averageRating
                                  ? Icons.star_half
                                  : Icons.star_border,
                              color: context.colors.attention,
                              size: 24,
                            ),
                          ),
                        ),
                        const Gap(4),
                        Text(
                          '$totalReviews reviews',
                          style: TextStyles.t2.copyWith(
                            fontSize: 14,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const Gap(24),

                // Rating Breakdown
                _buildRatingBar(context, 5, 0, totalReviews),
                _buildRatingBar(context, 4, 0, totalReviews),
                _buildRatingBar(context, 3, 0, totalReviews),
                _buildRatingBar(context, 2, 0, totalReviews),
                _buildRatingBar(context, 1, 0, totalReviews),
              ],
            ),
          ),
          const Gap(16),

          // Reviews List
          Expanded(
            child: reviews.isEmpty
                ? _buildEmptyState(context)
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: reviews.length,
                    itemBuilder: (context, index) {
                      return _buildReviewCard(context, reviews[index]);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRatingBar(BuildContext context, int stars, int count, int total) {
    final percentage = total > 0 ? count / total : 0.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Text(
            '$stars',
            style: TextStyles.t2.copyWith(
              fontSize: 14,
              color: context.colors.textSecondary,
            ),
          ),
          const Gap(4),
          Icon(Icons.star, size: 16, color: context.colors.attention),
          const Gap(8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: percentage,
                backgroundColor: context.colors.divider,
                valueColor: AlwaysStoppedAnimation<Color>(
                  context.colors.attention ?? context.colors.warning,
                ),
                minHeight: 8,
              ),
            ),
          ),
          const Gap(8),
          SizedBox(
            width: 30,
            child: Text(
              '$count',
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.colors.accent.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.star_outline,
              size: 64,
              color: context.colors.accent,
            ),
          ),
          const Gap(24),
          Text(
            'No reviews yet',
            style: TextStyles.t1.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Gap(8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              'Complete more rides to receive reviews from drivers',
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewCard(BuildContext context, Map<String, dynamic> review) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: context.colors.accent.withOpacity(0.1),
                backgroundImage: review['reviewerImage'] != null
                    ? NetworkImage(review['reviewerImage'])
                    : null,
                child: review['reviewerImage'] == null
                    ? Icon(Icons.person, color: context.colors.accent)
                    : null,
              ),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      review['reviewerName'] ?? 'Anonymous',
                      style: TextStyles.t1.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      review['date'] ?? '',
                      style: TextStyles.t2.copyWith(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: context.colors.attention?.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.star, size: 16, color: context.colors.attention),
                    const Gap(4),
                    Text(
                      '${review['rating'] ?? 0}',
                      style: TextStyles.t1.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (review['comment'] != null && review['comment'].isNotEmpty) ...[
            const Gap(12),
            Text(
              review['comment'],
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: context.colors.textPrimary,
                height: 1.5,
              ),
            ),
          ],
          if (review['tripInfo'] != null) ...[
            const Gap(12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.colors.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.directions_car,
                    size: 16,
                    color: context.colors.textSecondary,
                  ),
                  const Gap(8),
                  Text(
                    review['tripInfo'],
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
