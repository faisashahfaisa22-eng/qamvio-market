import 'package:qamvio_ui/qamvio_ui.dart' show MarketTitle;
import 'package:qamvio_pin/qamvio_pin.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

typedef RecordData = Map<String,dynamic>;
typedef Rows = List<RecordData>;
SupabaseClient get _db => Supabase.instance.client;

Future<dynamic> rpc(String op,[RecordData params=const {}]) async =>
  await _db.rpc('qm_admin_$op',params:params).timeout(const Duration(seconds:20));

Future<dynamic> control(String op,[String? id,RecordData data=const {}]) async =>
  await _db.rpc('qm_control_center',params:{'op':op,'target':id,'data':data})
    .timeout(const Duration(seconds:20));

const sections = {
 'fleet':'ژوندۍ نقشه او رایډران','orders':'فرمایشونه','shops':'دوکانونه',
 'products':'محصولات او تخفیفونه','users':'کاروونکي او مشتریان',
 'deliveries':'سپارنې','categories':'کټګورۍ','reviews':'ارزونې',
 'payouts':'د دوکاندارانو تادیات','rider_settlements':'د رایډرانو حسابونه',
 'refunds':'بېرته ورکړې','zones':'سیمې او د رسولو بیه',
};
const metrics = {
 'buyers_total':'مشتریان','shops_approved':'فعال دوکانونه','riders_total':'رایډران',
 'orders_total':'ټول فرمایشونه','orders_today':'ننني فرمایشونه',
 'orders_in_progress':'روان فرمایشونه','sales_today_afn':'نننی پلور (AFN)',
 'earned':'ټول کمېشن (AFN)','unsettled_cod_afn':'پاتې نغدې (AFN)',
 'pending_payouts_afn':'پاتې تادیات (AFN)','products_active':'فعال محصولات',
 'commission':'اصلي کمېشن ٪',
};

class ControlHome extends StatefulWidget {
  const ControlHome({super.key,required this.approvals,required this.logout});
  final WidgetBuilder approvals;
  final VoidCallback logout;
  @override
  State<ControlHome> createState()=>_HomeState();
}

class _HomeState extends State<ControlHome> {
  late Future<dynamic> summary=control('summary');
  void reload()=>setState(()=>summary=control('summary'));
  Future<void> open(WidgetBuilder builder) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:builder));
    if(mounted) reload();
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const MarketTitle('ADMIN', logo: 'assets/qamvio_admin.webp'),actions:[
      IconButton(onPressed:reload,icon:const Icon(Icons.refresh)),
      IconButton(onPressed:widget.logout,icon:const Icon(Icons.logout)),
    ]),
    body:ListView(padding:const EdgeInsets.all(14),children:[
      FutureBuilder<dynamic>(future:summary,builder:(context,snap){
        if(snap.hasError) return retry(reload);
        if(!snap.hasData) return const LinearProgressIndicator();
        return Wrap(spacing:6,runSpacing:6,children:[
          for(final item in metrics.entries)
            SizedBox(width:(MediaQuery.sizeOf(context).width-40)/2,
              child:Card(color:Theme.of(context).colorScheme.secondaryContainer,
                child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[
                  Text('${snap.data[item.key]??"—"}',style:Theme.of(context).textTheme.titleLarge),
                  Text(item.value,textAlign:TextAlign.center),
                ])))),
        ]);
      }),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:()=>open(widget.approvals),
        icon:const Icon(Icons.verified_user_outlined),label:const Text('د دوکان او رایډر غوښتنې')),
      FilledButton.tonalIcon(onPressed:()=>open((_)=>const FleetMap()),
        icon:const Icon(Icons.map_outlined),label:Text(sections['fleet']!)),
      for(final section in sections.entries.where((e)=>e.key!='fleet'))
        ListTile(title:Text(section.value),trailing:const Icon(Icons.chevron_left),
          onTap:()=>open((_)=>Records(section.key))),
      ListTile(leading:const Icon(Icons.percent),title:const Text('اصلي کمېشن بدلول'),
        onTap:()async{
          final input=await fields(context,'اصلي کمېشن',{'pct':'سلنه (۰ تر ۱۰۰)'});
          if(input==null || !context.mounted) return;
          await apply(context,'کمېشن ${input["pct"]}٪',()=>rpc('set_default_commission',{'p_commission_pct':num.parse(input['pct']!)}));
          if(mounted) reload();
        }),
      ListTile(leading:const Icon(Icons.campaign),title:const Text('اعلان او خبرتیا لېږل'),
        onTap:()=>notice(context,null)),
    ]),
  );
}

Widget retry(VoidCallback reload)=>Center(child:TextButton(onPressed:reload,
  child:const Text('معلومات ترلاسه نه شول، بیا هڅه وکړئ')));

Future<bool> apply(BuildContext context,String label,Future<dynamic> Function() action) async {
  final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
    title:const Text('تایید یې کوې؟'),content:Text(label),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('بېرته')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('تایید')),
    ]));
  if(yes!=true || !context.mounted) return false;
  final messenger=ScaffoldMessenger.of(context);
  try{
    await action();
    if(messenger.mounted) messenger.showSnackBar(const SnackBar(content:Text('ثبت شو')));
    return true;
  }catch(_){
    if(messenger.mounted) messenger.showSnackBar(const SnackBar(content:Text('تایید ونه شو. حالت تازه کړئ او معلومات وګورئ.')));
    return false;
  }
}

Future<Map<String,String>?> fields(BuildContext context,String title,Map<String,String> labels,[RecordData initial=const {}]) async {
  final key=GlobalKey<FormState>();
  final result=<String,String>{};
  return showDialog<Map<String,String>>(context:context,builder:(ctx)=>AlertDialog(
    title:Text(title),
    content:SingleChildScrollView(child:Form(key:key,child:Column(mainAxisSize:MainAxisSize.min,children:[
      for(final e in labels.entries) TextFormField(
        initialValue:initial[e.key]?.toString()??'',
        decoration:InputDecoration(labelText:e.value),
        validator:(v)=>e.key!='free_above' && (v??'').trim().isEmpty?'اړین دی':null,
        onSaved:(v)=>result[e.key]=v!.trim()),
    ]))),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('بېرته')),
      FilledButton(onPressed:(){
        if(!key.currentState!.validate()) return;
        key.currentState!.save();
        Navigator.pop(ctx,result);
      },child:const Text('مخکې')),
    ]));
}

Future<void> notice(BuildContext context,String? id) async {
  const groups={'buyer':'مشتریان','seller':'دوکانداران','rider':'رایډران','all':'ټول فعال کاروونکي'};
  final group=id!=null?'one':await showDialog<String>(context:context,builder:(ctx)=>
    SimpleDialog(title:const Text('ترلاسه کوونکي'),children:[
      for(final e in groups.entries) SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,e.key),child:Text(e.value)),
    ]));
  if(group==null || !context.mounted) return;
  final values=await fields(context,'خبرتیا',{'title':'سرلیک','body':'پیغام'});
  if(values==null || !context.mounted) return;
  await apply(context,'${groups[group]??"ټاکل شوی کاروونکی"}\n${values["title"]}\n${values["body"]}',
    ()=>control('notice',id,{...values,'group':group}));
}

class Records extends StatefulWidget {
  const Records(this.kind,{super.key,this.shop});
  final String kind;
  final String? shop;
  @override
  State<Records> createState()=>_RecordsState();
}

class _RecordsState extends State<Records> {
  String get kind=>widget.kind;
  String q='';
  String role='all';
  int offset=0;
  bool get paged=>!['zones','categories'].contains(kind);
  late Future<Rows> future=fetch();
  Future<Rows> fetch() async {
    final dynamic result=['zones','categories','products'].contains(kind)
      ? await control(kind,widget.shop,{'q':q,'offset':offset})
      : await rpc('list_$kind',{'p_limit':50,'p_offset':offset,
        if(kind=='users' && role!='all')'p_role':role,
        if(q.isNotEmpty) 'p_search':q});
    return (result as List).cast<RecordData>();
  }
  void reload(){if(mounted)setState(()=>future=fetch());}
  Future<void> act(String title,Future<dynamic> Function() operation) async {
    if(!mounted)return;
    await apply(context,title,operation);
    reload();
  }

  Future<void> setting([RecordData row=const {},bool toggle=false]) async {
    final zone=kind=='zones';
    final labels=zone?{'name':'نوم','province':'ولایت','district':'ولسوالي','base_fee':'اساسي بیه AFN',
      'per_kg_fee':'فی کیلو AFN','min_order':'لږ تر لږه فرمایش','free_above':'وړیا له (اختیاري)'}:
      {'name_ps':'پښتو','name_fa':'دري','name_en':'English','name_ur':'اردو'};
    final form=toggle?row:await fields(context,sections[kind]!,labels,row);
    if(form==null)return;
    await act(toggle?'حالت بدلول':sections[kind]!,()=>rpc(zone?'manage_delivery_zone':'manage_category',{
      for(final key in labels.keys) 'p_$key':form[key]==''?null:form[key],
      if(!zone)'p_parent_id':row['parent_id'],
      if(row['id']!=null)(zone?'p_zone_id':'p_category_id'):row['id'],
      'p_is_active':toggle?row['is_active']!=true:row['is_active']??true,
    }));
  }

  Future<void> input(String title,Map<String,String> labels,Future<dynamic> Function(Map<String,String>) operation,[RecordData initial=const {}]) async{
    final values=await fields(context,title,labels,initial);
    if(values!=null) await act('$title\n${values.values.join(" · ")}',()=>operation(values));
  }

  Widget button(String label,VoidCallback action)=>TextButton(onPressed:action,child:Text(label));

  List<Widget> actions(RecordData r){
    final status=r['status'];
    final id=r['id'];
    return [
      if(!paged)...[
        button('سمون',()=>setting(r)),button(r['is_active']==true?'بندول':'فعالول',()=>setting(r,true)),
      ],
      if(kind=='users')...[
        button('خبرتیا',()=>notice(context,r['user_id'])),
        if(r['user_id']!=_db.auth.currentUser?.id && !(r['roles'] as List? ?? []).contains('admin'))
          button(r['is_active']==true?'حساب بندول':'فعالول',()=>act('د حساب حالت بدلول · ${r["full_name"]}',
            ()=>rpc('deactivate_user',{'p_user_id':r['user_id'],'p_is_active':r['is_active']!=true}))),
      ],
      if(kind=='shops')...[
        button('محصولات',()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>Records('products',shop:r['shop_id'])))),
        button('پلور',()async{
          try{
            final v=await control('sales',r['shop_id']);
            if(!mounted)return;
            await showDialog<void>(context:context,builder:(_)=>AlertDialog(title:Text(r['shop_name']),
              content:Text('سپارل شوي: ${v["count"]}\nپلور: ${v["revenue"]} AFN\nکمېشن: ${v["fees"]} AFN')));
          }catch(_){reload();}
        }),
        button('پر نقشه ځای ټاکل',()async{
          final p=await Navigator.push<Pin>(context,MaterialPageRoute<Pin>(builder:(_)=>const PlacePicker(shop:true)));
          if(p!=null)await act('${r["shop_name"]} • ${p.lat}, ${p.lng}',
            ()=>control('shop_gps',r['shop_id'],{'lat':p.lat,'lng':p.lng}));
        }),
        button('د دوکان ځای',()=>input('د دوکان ځای',{'lat':'Latitude','lng':'Longitude'},
          (v)=>control('shop_gps',r['shop_id'],v))),
        if(status=='approved') button('کمېشن',()=>input('کمېشن',{'commission_pct':'٪'},
          (v)=>rpc('approve_shop',{'p_shop_id':r['shop_id'],'p_status':'approved','p_commission_pct':num.parse(v['commission_pct']!)}),r)),
        button(status=='approved'?'تعلیق':'تایید',()=>act('${r["shop_name"]} · ${status=="approved"?"تعلیق":"تایید"}',
          ()=>rpc('approve_shop',{'p_shop_id':r['shop_id'],'p_status':status=='approved'?'suspended':'approved',
            if(status!='pending')'p_commission_pct':r['commission_pct']}))),
      ],
      if(kind=='products')...[
        button(r['is_listed']==true?'پټول':'ښودل',()=>act(r['name'],()=>control('visibility',id,{'current':r['price'],'show':r['is_listed']!=true}))),
        if(r['regular_price']==null)button('تخفیف',()=>input(r['name'],{'price':'نوې کمه بیه AFN'},(v)=>control('discount',id,{'price':v['price'],'current':r['price']})))
        else button('تخفیف ختمول',()=>act('اصلي بیه ${r["regular_price"]}',()=>control('restore',id,{'current':r['price']}))),
      ],
      if(kind=='orders')...[
        if(status=='ready') button('رایډر ټاکل',()async{
          await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>FleetMap(order:r['order_id'])));
          reload();
        }),
        if(['placed','accepted','preparing','ready'].contains(status) && r['payment_status']=='unpaid')
          button('لغوه کول',()=>input(r['order_no'],{'body':'د لغوه کولو دلیل'},(v)=>control('cancel',r['order_id'],v))),
      ],
      if(kind=='reviews') button(r['is_visible']==true?'پټول':'ښودل',()=>act('ارزونه',()=>rpc('moderate_review',
        {'p_review_id':r['review_id'],'p_is_visible':r['is_visible']!=true}))),
      for(final action in financialActions(kind,status))
        button(action,()=>act('$action · ${r["order_no"]??r["shop_name"]??r["rider_name"]} · ${r["amount"]??r["cash_handed_over"]} AFN',
          ()=>kind=='rider_settlements'?rpc('review_cash_settlement',{'p_settlement_id':r['settlement_id'],'p_status':action}):
            rpc(kind=='refunds'?'process_refund':'process_payout',{
              if(kind=='refunds')'p_refund_id':r['refund_id'] else 'p_payout_id':r['payout_id'],'p_action':action}))),
    ];
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(sections[kind]!),actions:[
      if(!paged)IconButton(onPressed:()=>setting(),icon:const Icon(Icons.add)),
      IconButton(onPressed:reload,icon:const Icon(Icons.refresh)),
    ]),
    body:Column(children:[
      if(kind=='users')Wrap(spacing:6,children:[
        for(final e in const {'all':'ټول','buyer':'مشتریان','seller':'دوکانداران','rider':'رایډران'}.entries)
          ChoiceChip(label:Text(e.value),selected:role==e.key,onSelected:(_){role=e.key;offset=0;reload();}),
      ]),
      if(['users','shops','orders','deliveries','products','reviews'].contains(kind))
        Padding(padding:const EdgeInsets.all(12),child:TextField(
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'لټون'),
          textInputAction:TextInputAction.search,onSubmitted:(value){q=value.trim();offset=0;reload();})),
      Expanded(child:FutureBuilder<Rows>(future:future,builder:(context,snap){
        if(snap.hasError)return retry(reload);
        if(snap.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        final rows=snap.data!;
        return ListView.builder(padding:const EdgeInsets.all(12),itemCount:rows.length+1,itemBuilder:(_,i){
          if(i==rows.length)return Column(children:[
            if(rows.isEmpty)const Text('معلومات نشته'),
            Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
              if(offset>0)button('مخکېنۍ پاڼه',(){offset-=50;reload();}),
              if(paged && rows.length==50)button('بله پاڼه',(){offset+=50;reload();}),
            ]),
          ]);
          final r=rows[i];
          return Card(child:ExpansionTile(
            title:Text('${r["order_no"]??r["shop_name"]??r["name"]??r["name_ps"]??r["rider_name"]??r["full_name"]??"—"}'),
            subtitle:Text([r['status']??r['delivery_status'],r['shop'],r['phone'],r['district'],
              r['total']??r['price']??r['amount']??r['base_fee']].whereType<Object>().join(' · ')),
            childrenPadding:const EdgeInsets.all(12),
            expandedCrossAxisAlignment:CrossAxisAlignment.stretch,
            children:[
              for(final e in r.entries)
                if(e.value!=null && e.key!='id' && !e.key.endsWith('_id') && e.key!='proof_photo_path')
                  Text('${labels[e.key]??e.key.replaceAll("_"," ")} • ${e.value}'),
              Wrap(children:actions(r)),
            ]));
        });
      })),
    ]),
  );
}

const labels={'full_name':'نوم','phone':'ټیلیفون','shop_name':'دوکان','buyer_name':'مشتري',
 'price':'بیه','regular_price':'اصلي بیه','stock_qty':'موجودي','status':'حالت','total':'ټول',
 'delivery_fee':'کرایه','commission_pct':'کمېشن ٪','commission_amount':'کمېشن','amount':'مبلغ',
 'is_active':'فعال','district':'ولسوالي','province':'ولایت','roles':'دندې','order_no':'فرمایش',
 'rider_name':'رایډر','owner_name':'خاوند','delivery_street':'پته','base_fee':'اساسي بیه'};

List<String> financialActions(String kind,String? status)=>switch((kind,status)){
 ('refunds','requested')=>['approve','reject'],
 ('refunds','approved')=>['process'],
 ('payouts','requested')=>['paid','rejected'],
 ('rider_settlements','submitted')=>['verified','disputed'],
 _=><String>[],
};

LatLng? point(RecordData? r,[String prefix='']){
  final lat=double.tryParse('${r?["${prefix}lat"]}');
  final lng=double.tryParse('${r?["${prefix}lng"]}');
  if(lat==null || lng==null || !lat.isFinite || !lng.isFinite || lat.abs()>90 || lng.abs()>180)return null;
  return LatLng(lat,lng);
}

double km(LatLng? a,LatLng? b){
  if(a==null||b==null)return double.infinity;
  const rad=math.pi/180;
  final h=math.pow(math.sin((b.latitude-a.latitude)*rad/2),2)+
    math.cos(a.latitude*rad)*math.cos(b.latitude*rad)*math.pow(math.sin((b.longitude-a.longitude)*rad/2),2);
  return 12742*math.asin(math.sqrt(h.clamp(0,1)));
}

class FleetMap extends StatefulWidget{
  const FleetMap({super.key,this.order});
  final String? order;
  @override
  State<FleetMap> createState()=>_FleetState();
}
class _FleetState extends State<FleetMap>{
  final map=MapController();
  late final Timer timer;
  Rows? rows;
  LatLng? pickup;
  bool loading=false,failed=false;
  bool mapMoved=false;
  String? selected;
  @override
  void initState(){
    super.initState();
    refresh();
    timer=Timer.periodic(const Duration(seconds:12),(_){
      if(ModalRoute.of(context)?.isCurrent==true && WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed)refresh();
    });
  }
  @override
  void dispose(){timer.cancel();map.dispose();super.dispose();}
  Future<void> refresh() async {
    if(loading)return;
    loading=true;
    try{
      if(widget.order!=null) pickup=point(await control('pickup',widget.order));
      final data=(await control('fleet',widget.order) as List).cast<RecordData>()
        .where((r)=>widget.order==null || r['status']=='online').toList();
      if(widget.order!=null)data.sort((a,b)=>km(pickup,point(a)).compareTo(km(pickup,point(b))));
      if(mounted){
        final firstFix=data.map((row)=>point(row)).whereType<LatLng>().firstOrNull;
        if(!mapMoved && rows!=null && firstFix!=null && pickup==null){
          map.move(firstFix,13);
          mapMoved=true;
        }
        setState((){rows=data;failed=false;});
      }
    }catch(_){if(mounted)setState((){rows=null;failed=true;});}
    finally{loading=false;}
  }

  Color color(RecordData r)=>switch(r['status']){
    'busy'=>Colors.orange.shade800,'online'=>Colors.green.shade700,_=>Colors.red.shade700,
  };
  LatLng? destination(RecordData r)=>pickup??point(r,r['stage']=='picked_up'?'buyer_':'shop_');
  String distance(RecordData r){
    final d=km(point(r),destination(r));
    if(!d.isFinite)return '';
    return ' • ${d.toStringAsFixed(2)} km • نږدې ${(d*3).ceil()} دقیقې';
  }
  Marker pin(LatLng p,IconData icon,Color c,String title,{VoidCallback? tap})=>Marker(
    point:p,width:38,height:38,child:Tooltip(message:title,child:GestureDetector(
      onTap:tap,child:CircleAvatar(backgroundColor:c,child:Icon(icon,color:Colors.white,size:21)))));
  void focus(RecordData r){
    mapMoved=true;
    setState(()=>selected=r['id']);
    final pos=point(r)??destination(r);
    if(pos!=null)map.move(pos,15);
  }
  Future<void> assign(RecordData r) async {
    if(await apply(context,'${r["name"]} ته فرمایش سپارل${distance(r)}',
        ()=>control('assign',widget.order,{'rider':r['id']}))){
      if(mounted)Navigator.pop(context);
    }else if(mounted){await refresh();}
  }
  @override
  Widget build(BuildContext context){
    final data=rows;
    final markers=<Marker>[
      if(pickup!=null)pin(pickup!,Icons.store,Colors.indigo,'دوکان'),
      for(final r in data??<RecordData>[])...[
        if(point(r)!=null)pin(point(r)!,Icons.delivery_dining,color(r),r['name'],tap:()=>focus(r)),
        if(point(r,'shop_')!=null)pin(point(r,'shop_')!,Icons.store,Colors.indigo,r['shop']??'دوکان'),
        if(point(r,'buyer_')!=null)pin(point(r,'buyer_')!,Icons.home,Colors.purple,r['order_no']??'مشتري'),
      ],
    ];
    final first=markers.isEmpty?const LatLng(34.43,70.45):markers.first.point;
    return Scaffold(appBar:AppBar(title:Text(widget.order==null?'ژوندۍ نقشه':'د سیمې وزګار رایډران'),
      actions:[IconButton(onPressed:refresh,icon:const Icon(Icons.refresh))]),
      body:failed?retry(refresh):data==null?const Center(child:CircularProgressIndicator()):SafeArea(child:Column(children:[
        Expanded(flex:5,child:FlutterMap(mapController:map,options:MapOptions(initialCenter:first,initialZoom:13,maxZoom:18),children:[
          TileLayer(urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName:'com.qamvio.qamvio_admin',maxNativeZoom:18),
          MarkerLayer(markers:markers),
          Align(alignment:Alignment.bottomLeft,child:Material(color:Colors.white,
            child:InkWell(onTap:()=>launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
              child:const Text(' © OpenStreetMap contributors ',style:TextStyle(fontSize:12,color:Colors.black))))),
        ])),
        const Text('🟢 وزګار   🟠 بوخت   🔴 آفلاین   🏪 دوکان   🏠 مشتري',textAlign:TextAlign.center),
        if(widget.order!=null && pickup==null)const Text('د دوکان ځای ثبت نه دی، واټن نه شي محاسبه کېدای.'),
        const Text('مستقیم واټن • اټکلي وخت په ۲۰ km/h • د سړک مسیر نه دی',textAlign:TextAlign.center),
        if(markers.isEmpty)const Text('تازه موقعیت نشته'),
        Expanded(flex:4,child:data.isEmpty?const Center(child:Text('رایډر نشته')):ListView(children:[
          for(final r in [...data.where((v)=>v['id']==selected),...data.where((v)=>v['id']!=selected)])
            ListTile(selected:r['id']==selected,onTap:()=>focus(r),
              leading:Icon(Icons.circle,color:color(r),size:16),
              title:Text('${r["name"]} · ${r["zone"]}'),
              subtitle:Text('${r["status"]=="busy"?"بوخت":r["status"]=="online"?"آنلاین":"آفلاین"} ${r["order_no"]??""}${point(r)==null?" • GPS نشته":distance(r)}'),
              trailing:widget.order==null?null:TextButton(onPressed:()=>assign(r),child:Text(r==data.first && km(pickup,point(r)).isFinite?'تر ټولو نږدې':'ټاکل'))),
        ])),
      ])));
  }
}
