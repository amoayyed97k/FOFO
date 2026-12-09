import 'package:flutter/material.dart';

/// Lightweight native animation for the FOFO gift catalog and send feedback.
class FofoGiftAnimation extends StatefulWidget {
  final String emoji;
  final double size;
  const FofoGiftAnimation({super.key,this.emoji='🎁',this.size=34});
  @override State<FofoGiftAnimation> createState()=>_FofoGiftAnimationState();
}
class _FofoGiftAnimationState extends State<FofoGiftAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller=AnimationController(
    vsync:this,duration:const Duration(milliseconds:850),
  )..repeat(reverse:true);
  late final Animation<double> _scale=Tween<double>(begin:.86,end:1.14)
    .animate(CurvedAnimation(parent:_controller,curve:Curves.easeInOut));
  @override void dispose(){_controller.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>ScaleTransition(
    scale:_scale,child:Text(widget.emoji,style:TextStyle(fontSize:widget.size)),
  );
}
