import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/app_user.dart';
import '../models/expense.dart';
import '../utils/money_utils.dart';
import '../utils/split_calculator.dart';

class SplitInputsSection extends StatefulWidget{
  final int totalPaise;
  final String currentUid;
  final List<AppUser> participants;
  final SplitMode splitMode;
  final Map<String,double> inputs;
  final SplitCalculationResult calculationResult;
  final ValueChanged<SplitMode> onSplitModeChanged;
  final ValueChanged> onInputsChanged;
  const SplitInputsSection({
    super.key,
    required this.totalPaise,
    required this.currentUid,
    required this.participants,
    required this.splitMode,
    required this.inputs,
    required this.calculationResult,
    required this.onSplitModeChanged,
    required this.onInputsChanged,
  });
  @override
  State<SplitInputsSection> createState(){
    return _SplitInputsSectionState();
  }
}
class _SplitInputsSectionState extends State<SplitInputsSection>{
  final Map<String,TextEditingController> _controllers={};
  @override
  void initState(){
    super.initState();
    _syncControllers(forceOverwriteText:true);
  }
  @override
    void didUpdateWidget(covariant SplitInputsSection oldWidget) {
      super.didUpdateWidget(oldWidget);
      final modeChanged=oldWidget.splitMode!=widget.splitMode;
      final participantsChanged=!_hasSameParticipants(oldWidget.participants,widget.participants);
      if(modeChanged||participantsChanged){
        _syncControllers(forceOverwriteText: modeChanged);
      }
    }
  @override
  void dispose() {
    for(final controller in _controllers.values){
      controller.dispose();
    }
    super.dispose();
  }
  void _syncControllers({required bool forceOverwriteText}){
    final activeUids=widget.participants.map((u)=>u.uid).toSet();
    final removedUids=_controllers.keys.where((uid)=>!activeUids.contains(uid)).toList();
    for(final uid in removedUids){
      _controllers.remove(uid)?.dispose();
    }
    for(final user in widget.participants){
      final value=widget.inputs[user.uid]??_fallbackValueForMode();
      final formatted = _formatNumber(value,widget.splitMode);
      if(!_controllers.containsKey(user.uid)){
        _controllers[user.uid]=TextEditingController(text: formatted);
      }else if(forceOverwriteText){
        _controllers[user.uid]!.text==formatted;
      }
    }
  }
  bool _hasSameParticipants(List<AppUser> a,List<AppUser> b){
    if(a.length != b.length) return false;
    for(var i =0;i<a.length;i++){
      if(a[i].uid!=b[i].uid) return false;
    }
    return true;
  }
  void _resetToEqual(){
    final uids=widget.participants.map((u)=>u.uid).toList();
    late final Map<String,double> defaults;
    switch(widget.splitMode){
      case SplitMode.parts:
        defaults=SplitCalculator.defaultParts(uids);
      case SplitMode.percentage:
        defaults=SplitCalculator.defaultPercentages(uids);
      case SplitMode.amount:
        defaults=SplitCalculator.defaultAmountInRupees(totalPaise: widget.totalPaise, participantIds: uids);
    }
    for(final uid in uids){
      final value=defaults[uid]??0;
      _controllers[uid]?.text=_formatNumber(value,widget.splitMode);
    }
    widget.onInputsChanged(defaults);
  }
  void _onValueTyped(String uid,String rawText){
    final updated=Map<String,double>.from(widget.inputs);
    updated[uid]=double.tryParse(rawText.trim())??0.0;
    widget.onInputsChanged(updated);
  }
  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Split Method',style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600,),),
            TextButton.icon(onPressed: _resetToEqual,icon: const Icon(Icons.balance_outlined,size: 18,), label:Text('Reset equal'),),
          ],
        ),
        const SizedBox(height: 6),
        SegmentedButton<SplitMode>(
          segments: [
            ButtonSegment(value: SplitMode.parts,label: Text('Parts')),
            ButtonSegment(value: SplitMode.percentage,label: Text('%')),
            ButtonSegment(value: SplitMode.amount,label: Text('₹ Exact')),
          ],
          selected: {widget.splitMode},
          onSelectionChanged: (selection){
            widget.onSplitModeChanged(selection.first);
          },
        ),
        const SizedBox(height: 12,),
        ...widget.participants.map((user)=>_buildParticipantRow(user,theme)),
        const SizedBox(height: 8,),
        _buildStatusBanner(theme),
      ],
    );
  }
  Widget _buildParticipantRow(AppUser user,ThemeData theme){
    final isMe=user.uid==widget.currentUid;
    final controller=_controllers[user.uid];
    final computedPaise=widget.calculationResult.shares[user.uid];
    return Padding(padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMe?'You (${user.handleLabel})':user.displayName,
                style: const TextStyle(fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                computedPaise!=null?'Share: ${MoneyUtils.formatInr(computedPaise)}':user.handleLabel,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          )),
          SizedBox(width: 12,),
          SizedBox(
            width: 115,
            child: TextField(
              controller: controller,
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.d{0,2}')),
              ],
              decoration: InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
                prefixText: widget.splitMode==SplitMode.amount?'₹ ':null,
                suffixText: _suffixForMode(),
              ),
              onChanged: ((value) => _onValueTyped(user.uid, value)),
            ),
          )
        ],
      ),
    );
  }
  Widget _buildStatusBanner(ThemeData theme){
    final isValid=widget.calculationResult.isValid;
    final color=isValid?Colors.green.shade700:theme.colorScheme.error;
    final bgColor=isValid?Colors.green.withValues(alpha: 0.8):theme.colorScheme.errorContainer.withValues(alpha: 0.4);
    final message=isValid?'Split matches ${MoneyUtils.formatInr(widget.totalPaise)}':((widget.calculationResult.errorMassage)??'check split values');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12,vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            isValid?Icons.check_circle_outline:Icons.error_outline,
            size: 18,
            color: color,
          ),
          SizedBox(width: 8,),
          Expanded(child: Text(message,style: TextStyle(color: color,fontWeight: FontWeight.w500,fontSize: 13),)),
        ],
      ),
    );
  }
  double _fallbackValueForMode(){
    return widget.splitMode==SplitMode.parts?1.0:0.0;
  }
  String? _suffixForMode(){
    switch(widget.splitMode){
      case SplitMode.parts:
        return 'pt';
      case SplitMode.percentage:
        return '%';
      case SplitMode.amount:
        return null;
    }
  }
  String _formatNumber(double value,SplitMode mode){
    if(mode==SplitMode.amount){
      return value.toStringAsFixed(2);
    }
    if(value==value.roundToDouble()){
      return value.toInt().toString();
    }
    return mode==SplitMode.percentage?value.toStringAsFixed(2):value.toString();
  }
}