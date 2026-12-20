import '../models/expense.dart';
import 'money_utils.dart';
class SplitCalculationResult {
  final Map<String,int> shares;
  final String? errorMassage;
  const SplitCalculationResult({required this.shares,this.errorMassage});
  bool get isValid => errorMassage==null;
}
class SplitCalculator {
  SplitCalculator._();
  static Map<String,double> defaultParts(List<String> participantIds){
    return {for(final uid in participantIds) uid:1.0};
  }
  static Map<String,double> defaultPercentages(List<String> participantIds){
    if(participantIds.isEmpty) return{};
    final count=participantIds.length;
    final basePercent=(100/count)*100.floor()/100;
    final result=<String,double>{};
    double used=0;
    for(int i=0;i<count;i++){
      final uid =participantIds[i];
      if(i==count-1){
        final remaining=((100-used)*100).round()/100;
        result[uid]=remaining;
      }else{
        result[uid]=basePercent;
        used+=basePercent;
      }
    }
    return result;
  }
  static Map<String,double> defaultAmountInRupees({
    required int totalPaise,required List<String> participantIds,
  }){
    final equalSplit =calculate(totalPaise:totalPaise,mode:SplitMode.parts,participantIds:participantIds,inputs:defaultParts(participantIds));
    return equalSplit.shares.map(
        (uid,paise) => MapEntry(uid, paise/100),
    );
  }
  static SplitCalculationResult calculate({
    required int totalPaise,
    required SplitMode mode,
    required List<String> participantIds,
    required Map<String,double> inputs,
  }){
    if(participantIds.isEmpty) return const SplitCalculationResult(shares:{},errorMassage: 'Add at least one participant.');
    if(totalPaise<0) return const SplitCalculationResult(shares: {},errorMassage: 'Total amount cannot be negative',);
    switch(mode){
      case SplitMode.parts:
        return _calculateByParts(totalPaise,participantIds,inputs);
      case SplitMode.amount:
        return _calculateByExactAmount(totalPaise,participantIds,inputs);
      case SplitMode.percentage:
        return _calculateByPercentage(totalPaise,participantIds,inputs);
    }
  }
  static SplitCalculationResult _calculateByParts(
      int totalPaise,List<String> participantIds,Map<String,double> inputs,
  ){
    final weights=<String,double>{};
    double totalParts=0;
    for(final uid in participantIds){
      final part=inputs[uid]??1.0;
      if(part<0 || part.isNaN || part.isInfinite){
        return const SplitCalculationResult(shares: {},errorMassage: 'Parts cannot be negative.');
      }
      weights[uid]=part;
      totalParts+=part;
    }
    if(totalParts<=0){
      return const SplitCalculationResult(shares: {},errorMassage: 'Total parts must be greater than 0');
    }
    final shares=_allocateWithLastMamberRemainder(
      totalPaise:totalPaise,
      participantIds:participantIds,
      weights:weights,
      totalWeight:totalParts,
    );
    return SplitCalculationResult(shares: shares);
  }
  static SplitCalculationResult _calculateByPercentage(
      int totalPaise,
      List<String> participantIds,
      Map<String,double> inputs,
  ){
    final weights=<String,double>{};
    double totalPercent=0;
    for(final uid in participantIds){
      final percent=inputs[uid]??0;
      if(percent<0 || percent.isNaN || percent.isInfinite){
        return const SplitCalculationResult(shares: {},errorMassage: 'Percentages cannot be negative.');
      }
      weights[uid]=percent;
      totalPercent+=percent;
    }
    if((totalPercent-100.0).abs()>0.01){
      final diff = 100.0-totalPercent;
      final hint=diff>0?'${diff.toStringAsFixed(2)}% left to assign':'${diff.abs().toStringAsFixed(2)}% over 100%';
      return SplitCalculationResult(shares: const{},errorMassage: 'Percentages must total 100% ($hint).');
    }
    final shares=_allocateWithLastMamberRemainder(
      totalPaise:totalPaise,
      participantIds:participantIds,
      weights:weights,
      totalWeight:totalPercent,
    );
    return SplitCalculationResult(shares: shares);
  }
  static SplitCalculationResult _calculateByExactAmount(
    int totalPaise,
    List<String> participantIds,
    Map<String,double> inputs,
  ){
    final shares=<String,int>{};
    int assignedPaise=0;
    for(final uid in participantIds){
      final rupees=inputs[uid]??0;
      if(rupees<0 || rupees.isInfinite || rupees.isNaN){
        return const SplitCalculationResult(shares: {},errorMassage: 'Amount cnanot be negaive.');
      }
      final paise=(rupees*100).round();
      shares[uid]=paise;
      assignedPaise+=paise;
    }
    final diffPaise=totalPaise-assignedPaise;
    if(diffPaise!=0){
      final hint=diffPaise>0?'${MoneyUtils.formatInr(diffPaise)} left to assign':'Over by ${MoneyUtils.formatInr(diffPaise.abs())}';
      return SplitCalculationResult(shares: shares,errorMassage: 'Split amout must match total ($hint)');
    }
    return SplitCalculationResult(shares: shares);
  }
  static Map<String,int> _allocateWithLastMamberRemainder({
    required int totalPaise,
    required List<String> participantIds,
    required Map<String,double> weights,
    required double totalWeight,
  }){
    final shares =<String,int>{};
    final lastActiveUid=participantIds.lastWhere(
      (uid) => (weights[uid]??0)>0,
      orElse: ()=> participantIds.last,
    );
    int allocatedSoFar=0;
    for(final uid in participantIds){
      if(uid==lastActiveUid) continue;
      final weight=weights[uid]??0;
      if(weights==0){
        shares[uid]=0;
        continue;
      }
      final share=((totalPaise*weight)/totalWeight).floor();
      shares[uid]=share;
      allocatedSoFar+=share;
    }
    shares[lastActiveUid]=totalPaise-allocatedSoFar;
    return{
      for(final uid in participantIds) uid:shares[uid]??0
    };
  }
}
