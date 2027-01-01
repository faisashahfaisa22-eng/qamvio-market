import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<dynamic> marketOps(String op,[String? target, Map<String,dynamic> data=const {}]) async =>
    await Supabase.instance.client.rpc('qm_market_ops',params:{
      'op':op,'target':target,'data':data,
    }).timeout(const Duration(seconds:20));

class OrderSignals {
  RealtimeChannel? _channel;
  Timer? _timer;
  String? _uid;
  void listen(String name, VoidCallback refresh) {
    final db=Supabase.instance.client;
    final id=db.auth.currentUser?.id;
    if(id==_uid) return;
    dispose();
    if(id==null) return;
    _uid=id;
    _channel=db.channel('market-$name-$id-${identityHashCode(this)}')
      .onPostgresChanges(event:PostgresChangeEvent.all,schema:'public',table:'market_ticks',
        filter:PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'recipient',value:id),
        callback:(_){
          if(_uid!=id || db.auth.currentUser?.id!=id) return;
          _timer??=Timer(const Duration(milliseconds:600),(){
            _timer=null;
            if(_uid==id && db.auth.currentUser?.id==id) refresh();
          });
        }).subscribe();
  }
  void dispose(){
    _uid=null;
    _timer?.cancel();
    _timer=null;
    final channel=_channel;
    if(channel!=null) Supabase.instance.client.removeChannel(channel);
    _channel=null;
  }
}

Future<void> reportProblem(BuildContext context,String id,{bool rider=false}) async {
  var reason='';
  final send=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
    title:Text(rider?'د سپارلو ستونزه ثبت کړه':'شکایت ثبت کړه'),
    content:TextField(maxLength:500,maxLines:3,onChanged:(s)=>reason=s.trim(),
      decoration:const InputDecoration(labelText:'لامل ولیکه (لږ تر لږه ۳ توري)')),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لغوه')),
      FilledButton(onPressed:(){if(reason.length>=3) Navigator.pop(ctx,true);},child:const Text('ولېږه'))]));
  if(send!=true) return;
  try {
    await marketOps('report',id,{'reason':reason});
    if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ستونزه ثبت شوه، د فرمایش حالت نه دی بدل شوی.')));
  } catch(_){
    if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ثبت تایید نه شو، بیا هڅه وکړه.')));
  }
}

class OperationsCard extends StatefulWidget {
  const OperationsCard(this.op,this.title,{super.key,this.target});
  final String op,title;
  final String? target;
  @override
  State<OperationsCard> createState()=>_OperationsState();
}
class _OperationsState extends State<OperationsCard>{
  final signals=OrderSignals();
  late Future<dynamic> result;
  @override
  void initState(){
    super.initState();
    result=marketOps(widget.op,widget.target);
    signals.listen(widget.op,reload);
  }
  @override
  void dispose(){ signals.dispose(); super.dispose(); }
  void reload(){ if(mounted) setState(()=>result=marketOps(widget.op,widget.target)); }
  Future<void> change(String op,String? id,[Map<String,dynamic> data=const {}]) async {
    try{
      await marketOps(op,id,data);
      reload();
    }catch(_){
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('بدلون تایید نه شو. بیا هڅه وکړه.')));
    }
  }
  Future<void> settings(bool rates) async {
    final form=GlobalKey<FormState>();
    final data=<String,dynamic>{};
    final labels=rates?{'rider':'د رسولو له فیسه د ډرېور برخه ٪','discount':'د شرکت له خوا تخفیف ٪ (۰–۹۹)','points':'لږ تر لږه امتیازونه (۱ یا زیات)'}
      :{'amount':widget.target==null?'د شرکت ټول نور لګښتونه (AFN)':'د پلورل شویو توکو بیه او نور لګښتونه (AFN)'};
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(rates?'د راتلونکو فرمایشونو نرخونه':'د نن ورځې ټول لګښتونه بدل کړه'),
      content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(rates)const Text('له ټاکلي حد وروسته تخفیف پر هر نوي فرمایش تطبیقېږي. امتیازونه نه کمېږي.'),
        for(final entry in labels.entries)TextFormField(
          keyboardType:TextInputType.number,decoration:InputDecoration(labelText:entry.value),
          validator:(s){
            final n=int.tryParse(s??'');
            if(n==null || n<0 || (entry.key=='rider' && n>100) || (entry.key=='discount' && n>99) ||
              (entry.key=='points' && (n<1||n>100000)))return 'سم عدد ولیکه';
            data[entry.key]=n;
            return null;
          }),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لغوه')),
        FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(ctx,true);},child:const Text('ثبت او تایید'))]));
    if(mounted && ok==true)await change(rates?'rates':'costs',widget.target,data);
  }
  Future<void> hours() async {
    final start=await showTimePicker(context:context,helpText:'د پرانیستلو وخت',initialTime:const TimeOfDay(hour:8,minute:0));
    if(!mounted||start==null)return;
    final end=await showTimePicker(context:context,helpText:'د تړلو وخت',initialTime:const TimeOfDay(hour:18,minute:0));
    if(!mounted||end==null)return;
    String clock(TimeOfDay t)=>'${t.hour.toString().padLeft(2,"0")}:${t.minute.toString().padLeft(2,"0")}';
    final prep=await showDialog<int>(context:context,builder:(ctx)=>SimpleDialog(
      title:Text('${clock(start)} – ${clock(end)} (کابل)\nیو شان وختونه ۲۴ ساعته دي. د چمتو کولو وخت وټاکه'),
      children:[for(final n in [5,10,15,20,30,45,60,90,120])
        SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,n),child:Text('$n دقیقې'))]));
    if(prep!=null && mounted) await change('hours',widget.target,{'opens':clock(start),'closes':clock(end),'prep':prep});
  }
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[
    Row(children:[Expanded(child:Text(widget.title,style:Theme.of(context).textTheme.titleMedium)),
      IconButton(onPressed:reload,tooltip:'تازه کړه',icon:const Icon(Icons.refresh))]),
    FutureBuilder<dynamic>(future:result,builder:(_,snapshot){
      if(snapshot.hasError)return TextButton(onPressed:reload,child:const Text('معلومات ترلاسه نه شول، بیا هڅه وکړه'));
      if(!snapshot.hasData)return const LinearProgressIndicator();
      final rows=snapshot.data;
      if(rows is List) return Column(children:[
        if(rows.isEmpty)const Text('پرانیستی شکایت نشته'),
        for(final row in rows)ListTile(title:Text('${row["order_no"]} • ${row["reason"]}'),
          trailing:TextButton(onPressed:()async{
            final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('ستونزه حل شوه؟'),
              actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('نه')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('هو'))]));
            if(ok==true && mounted)await change('resolve',row['id'] as String);
          },child:const Text('حل شو')))]);
      return Column(children:[for(final e in (rows as Map).entries)
        Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[
          Expanded(child:Text(e.key.toString())),Flexible(child:Text(e.value.toString(),style:const TextStyle(fontWeight:FontWeight.bold)))]))]);
    }),
    if(widget.op=='admin')OutlinedButton(onPressed:()=>settings(true),child:const Text('کمېشن او تخفیف وټاکه')),
    if(widget.op=='profit')OutlinedButton(onPressed:()=>settings(false),child:const Text('ټول لګښتونه ثبت کړه')),
    if(widget.op=='seller')OutlinedButton.icon(onPressed:hours,icon:const Icon(Icons.schedule),label:const Text('وختونه بدل کړه')),
  ])));
}
