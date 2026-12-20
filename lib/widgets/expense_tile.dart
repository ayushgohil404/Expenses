import 'dart:math';
import 'package:flutter/material.dart';
import '../models/expense.dart';
import '../utils/money_utils.dart';
class ExpenseTile extends StatelessWidget{
  final Expense expense;
  final String currentUid;
  final bool isPersonalMode;
  final String? paidByLabel;
  final VoidCallback? onTap;
  const ExpenseTile({
    super.key,
    required this.expense,
    required this.currentUid,
    required this.isPersonalMode,
    this.paidByLabel,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context);
    final hasRecipt=expense.receiptUrl!=null&&expense.receiptUrl!.isEmpty;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12,vertical: 5),
      elevation: 0.5,
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Icon(
            _categoryIcon(expense.category),
            color: theme.colorScheme.onPrimaryContainer,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child:Text(
                expense.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if(hasRecipt) ...[
              const SizedBox(width: 6,),
              Icon(
              Icons.receipt_long_outlined,
              ),
            ],
          ],
        ),
        subtitle: Text(_buildSubtitle()),
        trailing: isPersonalMode?_buildPersonalTrailing(theme):_buildSplitTrailing(),
      ),
    );
  }
  String _buildSubtitle(){
    final categoryLabel=_categoryLabel(expense.category);
    final dateLabel=_formateShortDate(expense.createdAt);
    if(isPersonalMode){
      final source=expense.isSplit?'Form Split':'Personal';
      return '$categoryLabel . $source . $dateLabel';
    }
    final payer=paidByLabel??(expense.paidByUid==currentUid?'You':expense.paidByUid);
    return 'Total ${MoneyUtils.formatInr(expense.totalPaise)} . paid by $payer';
  }
  Widget _buildPersonalTrailing(ThemeData theme){
    final mySharePaise = expense.sharePaiseFor(currentUid);
    return Text(
      MoneyUtils.formatInr(mySharePaise),
      style: TextStyle(fontSize: 15,fontWeight: FontWeight.bold,color: theme.colorScheme.onSurface),
    );
  }
  Widget _buildSplitTrailing(){
    final netPaise=expense.netBalancePaiseFor(currentUid);
    if(netPaise==0){
      return Text(
        expense.isSolo?'Solo':'Settled',
        style: const TextStyle(fontSize: 13,color: Colors.grey,fontWeight: FontWeight.w500),
      );
    }
    final isOwedToMe=netPaise>0;
    final color=isOwedToMe?Colors.green.shade700:Colors.red.shade700;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(isOwedToMe?'You get':'You owe',
          style: TextStyle(fontSize: 11,color: color),
        ),
        Text(
          MoneyUtils.formatInr(netPaise.abs()),
          style:TextStyle(fontSize: 14,fontWeight: FontWeight.bold,color: color),
        ),
      ],
    );
  }
  IconData _categoryIcon(ExpenseCategory category){
    switch(category){
      case ExpenseCategory.food:
        return Icons.restaurant_outlined;
      case ExpenseCategory.travel:
        return Icons.directions_car_filled_outlined;
      case ExpenseCategory.shopping:
        return Icons.shopping_bag_outlined;
      case ExpenseCategory.bills:
        return Icons.bolt_outlined;
      case ExpenseCategory.entertainment:
        return Icons.movie_outlined;
      case ExpenseCategory.other:
        return Icons.category_outlined;
    }
  }
  String _categoryLabel(ExpenseCategory category){
    final raw=category.name;
    return raw[0].toUpperCase()+raw.substring(1);
  }
  String _formateShortDate(DateTime date){
    const months=[
      'Jan','Fen','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'
    ];
    return '${date.day} ${months[date.month-1]}';
  }
}