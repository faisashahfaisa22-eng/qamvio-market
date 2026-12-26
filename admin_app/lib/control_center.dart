import 'package:qamvio_ui/qamvio_ui.dart' show MarketTitle, QamvioAboutButton;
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
 'buyers_total':'مشتریان',
 'sellers_total':'ثبت شوي پلورونکي',
 'shops_total':'ټول دوکانونه',
 'shops_approved':'تایید شوي دوکانونه',
 'shops_pending':'د تایید په انتظار',
 'shops_suspended':'تعلیق شوي دوکانونه',
 'riders_total':'رایډران',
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
      const QamvioAboutButton(),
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
                  Text('${item.key=="shops_total" ? ((snap.data['shops_approved']??0) as num) + ((snap.data['shops_pending']??0) as num) + ((snap.data['shops_suspended']??0) as num) : snap.data[item.key]??"—"}',style:Theme.of(context).textTheme.titleLarge),
                  Text(item.value,textAlign:TextAlign.center),
                ])))),
        ]);
      }),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:()=>open(widget.approvals),
        icon:const Icon(Icons.verified_user_outlined),label:const Text('د دوکان او رایډر غوښتنې')),

      const SizedBox(height:12),
      const AdminMarketplacePreview(),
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


class _AdminMarketplaceData {
  const _AdminMarketplaceData({required this.shops, required this.products, required this.shopNames});
  final Rows shops;
  final Rows products;
  final Map<String, String> shopNames;
}

class AdminMarketplacePreview extends StatefulWidget {
  const AdminMarketplacePreview({super.key});

  @override
  State<AdminMarketplacePreview> createState() => _AdminMarketplacePreviewState();
}

class _AdminMarketplacePreviewState extends State<AdminMarketplacePreview> {
  late Future<_AdminMarketplaceData> preview = loadPreview();

  Future<_AdminMarketplaceData> loadPreview() async {
    final shopRows = await _db
        .from('shops')
        .select('id,name,district,created_at')
        .eq('status', 'approved')
        .order('created_at', ascending: false)
        .limit(4);
    final shops = Rows.from(shopRows);

    final recentProducts = await _db
        .from('products')
        .select('id,shop_id,name,price,updated_at')
        .eq('is_listed', true)
        .order('updated_at', ascending: false)
        .limit(20);
    final productRows = Rows.from(recentProducts);
    final shopIds = productRows.map((row) => row['shop_id'].toString()).toSet().toList();
    final shopNames = <String, String>{};
    final approvedShopIds = <String>{};
    if (shopIds.isNotEmpty) {
      final productShops = await _db
          .from('shops')
          .select('id,name,status')
          .inFilter('id', shopIds);
      for (final shop in Rows.from(productShops)) {
        if (shop['status'] == 'approved') {
          final id = shop['id'].toString();
          approvedShopIds.add(id);
          shopNames[id] = shop['name']?.toString() ?? 'دوکان';
        }
      }
    }
    final products = productRows
        .where((row) => approvedShopIds.contains(row['shop_id'].toString()))
        .take(4)
        .toList();
    return _AdminMarketplaceData(shops: shops, products: products, shopNames: shopNames);
  }

  void openRecords(String kind) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => Records(kind)),
    );
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: FutureBuilder<_AdminMarketplaceData>(
            future: preview,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(18),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return Row(
                  children: [
                    const Expanded(child: Text('د بازار لنډیز ترلاسه نه شو.')),
                    TextButton(
                      onPressed: () => setState(() => preview = loadPreview()),
                      child: const Text('بیا هڅه'),
                    ),
                  ],
                );
              }
              final data = snapshot.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'د QAMVIO د بازار لنډیز',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        tooltip: 'تازه کول',
                        onPressed: () => setState(() => preview = loadPreview()),
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  const Text('وروستي تایید شوي دوکانونه',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  if (data.shops.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('تر اوسه تایید شوي دوکانونه نشته.'),
                    )
                  else
                    ...data.shops.map((shop) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.storefront_outlined),
                          title: Text(shop['name']?.toString() ?? 'دوکان'),
                          subtitle: Text(shop['district']?.toString() ?? ''),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => openRecords('shops'),
                        )),
                  const Divider(),
                  const Text('وروستي لیست شوي محصولات',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  if (data.products.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('تر اوسه عام محصولات نه دي لیست شوي.'),
                    )
                  else
                    ...data.products.map((product) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.inventory_2_outlined),
                          title: Text(product['name']?.toString() ?? 'محصول'),
                          subtitle: Text(
                            data.shopNames[product['shop_id'].toString()] ?? 'دوکان',
                          ),
                          trailing: Text(
                            '${(product['price'] as num?)?.toInt() ?? 0} AFN',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onTap: () => openRecords('products'),
                        )),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => openRecords('shops'),
                          child: const Text('ټول دوکانونه'),
                        ),
                        TextButton(
                          onPressed: () => openRecords('products'),
                          child: const Text('ټول محصولات'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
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
 'reason':'د غوښتنې دلیل','delivery_fee':'کرایه','commission_pct':'کمېشن ٪','commission_amount':'کمېشن','amount':'مبلغ',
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

const fleetLabels = {'all':'ټول','online':'وزګار','busy':'بوخت','offline':'آفلاین','gps':'ژوندی GPS'};

String fleetText(dynamic value) => value?.toString().trim() ?? '';

String lastContact(dynamic value, DateTime now) {
  final date = DateTime.tryParse(fleetText(value));
  if (date == null) return 'نه ده ثبت شوې';
  final delta = now.difference(date);
  if (delta.inSeconds < 60) return 'همدا اوس';
  if (delta.inMinutes < 60) return '${delta.inMinutes} دقیقې مخکې';
  if (delta.inHours < 24) return '${delta.inHours} ساعته مخکې';
  return '${delta.inDays} ورځې مخکې';
}

Rows enrichFleet(Rows data, Rows details) {
  final byId = {for(final d in details) d['rider_id']: d};
  return [for(final r in data) {
    ...r,
    'phone':byId[r['id']]?['phone'],
    'vehicle_type':byId[r['id']]?['vehicle_type'],
  }];
}

bool matchesRider(RecordData r,String filter,String search) {
  if(filter=='gps' ? point(r)==null : filter!='all' && r['status']!=filter) return false;
  return ['name','phone','vehicle_no','zone','order_no','shop']
    .map((key)=>fleetText(r[key])).join(' ').toLowerCase().contains(search.trim().toLowerCase());
}

class FleetMap extends StatefulWidget {
  const FleetMap({super.key,this.order});
  final String? order;
  @override
  State<FleetMap> createState()=>_FleetState();
}

RecordData freshFleetRow(RecordData row,DateTime now){
  final updated=DateTime.tryParse('${row["updated"]}');
  if(updated==null || updated.isAfter(now.add(const Duration(seconds:5))) ||
      now.difference(updated)>const Duration(seconds:25)){
    return {...row,'lat':null,'lng':null};
  }
  return row;
}

LatLng? firstFleetFix(Rows rows,String filter,String search)=>rows
    .where((r)=>matchesRider(r,filter,search)).map((r)=>point(r)).whereType<LatLng>().firstOrNull;

class _FleetState extends State<FleetMap> with WidgetsBindingObserver {
  final map=MapController();
  late final Timer timer;
  Rows? rows;
  LatLng? pickup;
  DateTime? synced;
  bool loading=false, failed=false, partial=false;
  String filter='all',search='';
  String? selected;
  bool? showMap;
  Timer? retryTiles;
  int tileEpoch=0;
  bool tileError=false;
  void reloadTiles(){
    retryTiles?.cancel();
    setState((){tileEpoch++;tileError=false;});
  }
  void tileFailed(int epoch){
    scheduleMicrotask((){
      if(!mounted || epoch!=tileEpoch || tileError)return;
      setState((){tileError=true;});
      if(epoch==0)retryTiles=Timer(const Duration(seconds:4),(){
        if(mounted && showMap!=false)reloadTiles();
      });
    });
  }
  final list=ScrollController();

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
    timer=Timer.periodic(const Duration(seconds:8),(_){
      if(ModalRoute.of(context)?.isCurrent==true && WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed)refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed && ModalRoute.of(context)?.isCurrent==true) refresh();
  }

  @override
  void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    timer.cancel();
    retryTiles?.cancel();
    list.dispose();
    map.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    if(loading)return;
    loading=true;
    try{
      if(widget.order!=null) pickup=point(await control('pickup',widget.order));
      final results=await Future.wait<dynamic>([
        control('fleet',widget.order),
        rpc('rider_presence').timeout(const Duration(seconds:6)).catchError((Object _) => null),
      ]);
      final details=results[1]?['riders'] as List?;
      final received=DateTime.now();
      final data=enrichFleet((results[0] as List).cast<RecordData>(),
        details?.cast<RecordData>()??<RecordData>[])
        .map((r)=>freshFleetRow(r,received))
        .where((r)=>widget.order==null || r['status']=='online').toList();
      if(widget.order!=null)data.sort((a,b)=>km(pickup,point(a)).compareTo(km(pickup,point(b))));
      if(!mounted)return;
      final previous=firstFleetFix(rows??[],filter,search);
      setState((){
        rows=data;
        synced=DateTime.now();
        partial=details==null;
        failed=false;
      });
      if(selected!=null){
        final chosen=data.where((r)=>r['id']==selected).firstOrNull;
        if(chosen!=null)centerOn(point(chosen));
      }else if(previous==null && showMap==true){
        centerOn(firstFleetFix(data,filter,search));
      }
    }catch(_){if(mounted)setState((){rows=null;failed=true;});}
    finally{loading=false;}
  }

  void centerOn(LatLng? pos){
    if(pos==null)return;
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted && showMap==true && rows!=null)map.move(pos,17);
    });
  }

  Color color(RecordData r)=>switch(r['status']){
    'busy'=>Colors.orange.shade800,'online'=>Colors.green.shade700,_=>Colors.red.shade700,
  };
  LatLng? destination(RecordData r)=>pickup??point(r,r['stage']=='picked_up'?'buyer_':'shop_');
  String distance(RecordData r){
    final d=km(point(r),destination(r));
    if(!d.isFinite)return '';
    return '${d.toStringAsFixed(2)} km • نږدې ${(d*3).ceil()} دقیقې';
  }

  void focus(RecordData r,{LatLng? target}){
    final pos=target??point(r);
    setState((){
      selected=target==null?r['id']:null;
      showMap=true;
    });
    centerOn(pos);
    if(list.hasClients)list.jumpTo(0);
  }

  Future<void> assign(RecordData r) async {
    if(await apply(context,'${r["name"]} ته فرمایش سپارل ${distance(r)}',
        ()=>control('assign',widget.order,{'rider':r['id']}))){
      if(mounted)Navigator.pop(context);
    }else if(mounted){await refresh();}
  }

  Future<void> requestGps(RecordData r) async {
    const message='که موقعیت شریکول غواړې، د Rider اپ کې آنلاین شه، د اډمین لپاره ژوندی GPS فعال کړه او د موقعیت اجازه ورکړه.';
    await apply(context,'${r["name"]}\n$message',()=>control('notice',r['id'],{
      'title':'د موقعیت غوښتنه','body':message,
    }));
  }

  Future<void> call(String number) async {
    try {
      if(await launchUrl(Uri(scheme:'tel',path:number.replaceAll(RegExp(r'[^0-9+]'),''))))return;
    } catch (_) {}
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:SelectableText(number)));
  }

  Future<void> orderInfo(String number) async {
    final future=rpc('list_orders',{'p_search':number,'p_limit':20});
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,
      builder:(ctx)=>SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(18),
        child:FutureBuilder<dynamic>(future:future,builder:(_,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
          final order=(snapshot.data as List?)?.cast<RecordData>().where((e)=>e['order_no']==number).firstOrNull;
          if(order==null)return const Text('د فرمایش معلومات ترلاسه نه شول');
          final phone=fleetText(order['buyer_phone']);
          return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(number,style:Theme.of(ctx).textTheme.titleLarge),
            Text('دوکان • ${order["shop_name"]}'),
            Text('مشتري • ${order["buyer_name"]}'),
            Text('پته • ${order["delivery_district"]}، ${order["delivery_street"]}'),
            Text('ټول • ${order["total"]} AFN   |   کرایه • ${order["delivery_fee"]} AFN'),
            if(phone.isNotEmpty)OutlinedButton.icon(onPressed:()=>call(phone),icon:const Icon(Icons.call),label:Text(phone,textDirection:TextDirection.ltr)),
          ]);
        }))));
  }

  void gpsHelp()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
    title:const Text('موقعیت څنګه ښکاري؟'),
    content:const SingleChildScrollView(child:Text('آنلاین حالت د اپ اړیکه ښيي. د نقشې لپاره جلا اجازه پکار ده.\n\n۱. په Rider کې آنلاین شه.\n۲. «د اډمین لپاره ژوندی GPS» فعال کړه.\n۳. د موبایل موقعیت او انټرنېټ فعال کړه او د دقیق موقعیت اجازه ورکړه.\n۴. په اډمین کې نقشه تازه کړه.\n\nله یوې دقیقې زوړ موقعیت پټېږي. د مشتری لپاره شریکول جلا دي.')),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('سمه ده'))]));

  Widget riderCard(RecordData r,bool nearest){
    final gps=point(r);
    final phone=fleetText(r['phone']);
    final vehicle=[r['vehicle_type'],r['vehicle_no']].map(fleetText).where((v)=>v.isNotEmpty).join(' • ');
    final order=fleetText(r['order_no']);
    final online=r['status']!='offline';
    final since=lastContact(r['last_seen_at'],DateTime.now());
    final eta=distance(r);
    return Card(key:ValueKey(r['id']),margin:const EdgeInsets.only(bottom:10),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18),
        side:BorderSide(color:selected==r['id']?color(r):Theme.of(context).colorScheme.outlineVariant)),
      child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          CircleAvatar(backgroundColor:color(r),foregroundColor:Colors.white,child:const Icon(Icons.delivery_dining)),
          const SizedBox(width:10),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(r['name'],style:Theme.of(context).textTheme.titleMedium),
            Text(fleetText(r['zone'])),
          ])),
          Text(fleetLabels[r['status']]??'',style:TextStyle(color:color(r),fontWeight:FontWeight.bold)),
        ]),
        const Divider(height:22),
        Text('وروستۍ اړیکه • $since'),
        if(vehicle.isNotEmpty)Text('موټر یا موټرسایکل • $vehicle'),
        if(order.isEmpty)const Text('روان فرمایش نشته') else ...[
          Text('فرمایش • $order • ${r["stage"]=="picked_up"?"د مشتري پر لور":"د دوکان پر لور"}'),
          Text('دوکان • ${r["shop"]??"—"}'),
        ],
        const SizedBox(height:6),
        Row(children:[
          Icon(gps==null?Icons.gps_off:Icons.gps_fixed,size:18,color:gps==null?Colors.orange.shade800:Colors.green),
          const SizedBox(width:8),
          Expanded(child:Text(gps==null?(online?'تازه موقعیت نه دی ترلاسه شوی':'آفلاین دی، موقعیت نه ښکاري'):
            'GPS • ${DateTime.parse(r["updated"]).toLocal().toString().substring(11,19)}')),
        ]),
        if(gps!=null)SelectableText('${gps.latitude.toStringAsFixed(5)}, ${gps.longitude.toStringAsFixed(5)}',textDirection:TextDirection.ltr),
        if(eta.isNotEmpty)Text('$eta\nمستقیم واټن، اټکلی وخت په ۲۰ km/h'),
        Wrap(spacing:8,children:[
          if(phone.isNotEmpty)TextButton.icon(onPressed:()=>call(phone),icon:const Icon(Icons.call_outlined),label:Text(phone,textDirection:TextDirection.ltr)),
          if(gps!=null)TextButton.icon(onPressed:()=>focus(r),icon:const Icon(Icons.my_location),label:const Text('رایډر وښیه')),
          if(gps==null && online)TextButton.icon(onPressed:()=>requestGps(r),icon:const Icon(Icons.send_outlined),label:const Text('موقعیت وغواړه')),
          if(order.isNotEmpty)TextButton(onPressed:()=>orderInfo(order),child:const Text('د فرمایش معلومات')),
          if(point(r,'shop_')!=null)TextButton(onPressed:()=>focus(r,target:point(r,'shop_')),child:const Text('دوکان')),
          if(point(r,'buyer_')!=null)TextButton(onPressed:()=>focus(r,target:point(r,'buyer_')),child:const Text('مشتري')),
          TextButton(onPressed:()=>notice(context,r['id']),child:const Text('خبرتیا')),
        ]),
        if(widget.order!=null)FilledButton(onPressed:()=>assign(r),child:Text(nearest?'نږدې رایډر ټاکل':'رایډر ټاکل')),
      ])));
  }
  Marker pin(LatLng p,IconData icon,Color c,String title,{VoidCallback? tap})=>Marker(
    point:p,width:44,height:84,child:Tooltip(message:title,child:GestureDetector(
      onTap:tap,behavior:HitTestBehavior.opaque,child:Stack(alignment:Alignment.center,children:[
        Positioned(top:0,child:CircleAvatar(radius:17,backgroundColor:c,child:Icon(icon,color:Colors.white,size:20))),
        Container(width:14,height:14,decoration:BoxDecoration(shape:BoxShape.circle,
          color:c,border:Border.all(color:Colors.white,width:2))),
      ]))));

  @override
  Widget build(BuildContext context){
    final all=rows??<RecordData>[];
    final data=all.where((r)=>matchesRider(r,filter,search)).toList();
    final live=data.where((r)=>point(r)!=null).length;
    final ordered=[...data.where((r)=>r['id']==selected),...data.where((r)=>r['id']!=selected)];
    final markers=<Marker>[
      if(pickup!=null)pin(pickup!,Icons.store,Colors.indigo,'دوکان'),
      for(final r in ordered)...[
        if(point(r,'shop_')!=null)pin(point(r,'shop_')!,Icons.store,Colors.indigo,r['shop']??'دوکان'),
        if(point(r,'buyer_')!=null)pin(point(r,'buyer_')!,Icons.home,Colors.purple,r['order_no']??'مشتري'),
        if(point(r)!=null)pin(point(r)!,Icons.delivery_dining,color(r),r['name'],tap:()=>focus(r)),
      ],
    ];
    final first=ordered.map((r)=>point(r)).whereType<LatLng>().firstOrNull??
      markers.firstOrNull?.point??const LatLng(34.43,70.45);
    final epoch=tileEpoch;
    final visible=showMap??markers.isNotEmpty;
    return Scaffold(appBar:AppBar(title:Text(widget.order==null?'ژوندۍ نقشه':'د سیمې وزګار رایډران'),
      actions:[
        IconButton(onPressed:gpsHelp,tooltip:'د GPS لارښود',icon:const Icon(Icons.help_outline)),
        IconButton(onPressed:refresh,tooltip:'تازه کول',icon:const Icon(Icons.refresh)),
      ]),
      body:failed?retry(refresh):rows==null?const Center(child:CircularProgressIndicator()):SafeArea(
        child:ListView(controller:list,padding:const EdgeInsets.fromLTRB(12,4,12,16),children:[
          Row(children:[
            Expanded(child:Text('وروستی تازه والی • ${TimeOfDay.fromDateTime(synced!).format(context)}')),
            TextButton.icon(onPressed:()=>setState((){showMap=!visible;selected=null;}),
              icon:Icon(visible?Icons.expand_less:Icons.map_outlined),
              label:Text(visible?'نقشه پټه کړه':'نقشه وښیه')),
          ]),
          Wrap(spacing:6,runSpacing:2,children:[
            for(final e in fleetLabels.entries)
              if(widget.order==null || ['all','gps'].contains(e.key))
                ChoiceChip(label:Text('${e.value}  ${all.where((r)=>matchesRider(r,e.key,"")).length}'),
                  selected:filter==e.key,onSelected:(_)=>setState((){
                    filter=e.key;selected=null;showMap=null;
                  })),
          ]),
          const SizedBox(height:8),
          TextField(onChanged:(value)=>setState((){search=value;selected=null;showMap=null;}),
            decoration:const InputDecoration(isDense:true,border:OutlineInputBorder(),
              prefixIcon:Icon(Icons.search),hintText:'نوم، شمېره، سیمه یا فرمایش')),
          const SizedBox(height:10),
          if(visible)SizedBox(height:MediaQuery.sizeOf(context).height*.33,child:ClipRRect(
            borderRadius:BorderRadius.circular(16),child:FlutterMap(mapController:map,
              options:MapOptions(initialCenter:first,initialZoom:live==1 && markers.length==1?17:13,maxZoom:18),
              children:[
                TileLayer(key:ValueKey(epoch),
                  errorTileCallback:(tile,error,stack)=>tileFailed(epoch),
                  evictErrorTileStrategy:EvictErrorTileStrategy.dispose,
                  urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName:'com.qamvio.qamvio_admin',maxNativeZoom:18),
                MarkerLayer(markers:markers),
                Align(alignment:Alignment.bottomLeft,child:Material(color:Colors.white,
                  child:InkWell(onTap:()=>launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
                    child:const Text(' © OpenStreetMap contributors ',style:TextStyle(fontSize:12,color:Colors.black))))),
              ]))),
          if(visible)TextButton.icon(onPressed:reloadTiles,icon:const Icon(Icons.refresh),
            label:Text(tileError?'نقشه بشپړه نه ده راښکته شوې، بیا هڅه وکړئ':'نقشه بیا پورته کړئ')),
          if(widget.order!=null && pickup==null)const Text('د دوکان ځای ثبت نه دی، واټن نه شي محاسبه کېدای.'),
          if(partial)const Text('د اړیکو معلومات ترلاسه نه شول. بیا یې تازه کړئ.'),
          if(live==0 && (filter=='gps'||data.any((r)=>r['status']!='offline')))
            Card(color:Theme.of(context).colorScheme.secondaryContainer,
              child:ListTile(onTap:gpsHelp,leading:const Icon(Icons.location_off_outlined),
                title:const Text('تازه GPS نشته'),
                subtitle:const Text('د رایډر تازه موقعیت نه دی رارسېدلی. په Rider کې د GPS سیګنال او د دقیق ځای اجازه وګورئ.'))),
          if(ordered.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Center(child:Text('رایډر ونه موندل شو'))),
          const SizedBox(height:8),
          for(final r in ordered)riderCard(r,r==all.first && km(pickup,point(r)).isFinite),
        ])));
  }
}
