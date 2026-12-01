// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'models.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$RemoteCommand {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'RemoteCommand()';
}


}

/// @nodoc
class $RemoteCommandCopyWith<$Res>  {
$RemoteCommandCopyWith(RemoteCommand _, $Res Function(RemoteCommand) __);
}


/// Adds pattern-matching-related methods to [RemoteCommand].
extension RemoteCommandPatterns on RemoteCommand {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RemoteCommand_PlayPause value)?  playPause,TResult Function( RemoteCommand_Stop value)?  stop,TResult Function( RemoteCommand_Seek value)?  seek,TResult Function( RemoteCommand_Next value)?  next,TResult Function( RemoteCommand_Previous value)?  previous,TResult Function( RemoteCommand_SetVolume value)?  setVolume,TResult Function( RemoteCommand_ToggleMute value)?  toggleMute,TResult Function( RemoteCommand_SetAudio value)?  setAudio,TResult Function( RemoteCommand_SetSubtitle value)?  setSubtitle,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RemoteCommand_PlayPause() when playPause != null:
return playPause(_that);case RemoteCommand_Stop() when stop != null:
return stop(_that);case RemoteCommand_Seek() when seek != null:
return seek(_that);case RemoteCommand_Next() when next != null:
return next(_that);case RemoteCommand_Previous() when previous != null:
return previous(_that);case RemoteCommand_SetVolume() when setVolume != null:
return setVolume(_that);case RemoteCommand_ToggleMute() when toggleMute != null:
return toggleMute(_that);case RemoteCommand_SetAudio() when setAudio != null:
return setAudio(_that);case RemoteCommand_SetSubtitle() when setSubtitle != null:
return setSubtitle(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RemoteCommand_PlayPause value)  playPause,required TResult Function( RemoteCommand_Stop value)  stop,required TResult Function( RemoteCommand_Seek value)  seek,required TResult Function( RemoteCommand_Next value)  next,required TResult Function( RemoteCommand_Previous value)  previous,required TResult Function( RemoteCommand_SetVolume value)  setVolume,required TResult Function( RemoteCommand_ToggleMute value)  toggleMute,required TResult Function( RemoteCommand_SetAudio value)  setAudio,required TResult Function( RemoteCommand_SetSubtitle value)  setSubtitle,}){
final _that = this;
switch (_that) {
case RemoteCommand_PlayPause():
return playPause(_that);case RemoteCommand_Stop():
return stop(_that);case RemoteCommand_Seek():
return seek(_that);case RemoteCommand_Next():
return next(_that);case RemoteCommand_Previous():
return previous(_that);case RemoteCommand_SetVolume():
return setVolume(_that);case RemoteCommand_ToggleMute():
return toggleMute(_that);case RemoteCommand_SetAudio():
return setAudio(_that);case RemoteCommand_SetSubtitle():
return setSubtitle(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RemoteCommand_PlayPause value)?  playPause,TResult? Function( RemoteCommand_Stop value)?  stop,TResult? Function( RemoteCommand_Seek value)?  seek,TResult? Function( RemoteCommand_Next value)?  next,TResult? Function( RemoteCommand_Previous value)?  previous,TResult? Function( RemoteCommand_SetVolume value)?  setVolume,TResult? Function( RemoteCommand_ToggleMute value)?  toggleMute,TResult? Function( RemoteCommand_SetAudio value)?  setAudio,TResult? Function( RemoteCommand_SetSubtitle value)?  setSubtitle,}){
final _that = this;
switch (_that) {
case RemoteCommand_PlayPause() when playPause != null:
return playPause(_that);case RemoteCommand_Stop() when stop != null:
return stop(_that);case RemoteCommand_Seek() when seek != null:
return seek(_that);case RemoteCommand_Next() when next != null:
return next(_that);case RemoteCommand_Previous() when previous != null:
return previous(_that);case RemoteCommand_SetVolume() when setVolume != null:
return setVolume(_that);case RemoteCommand_ToggleMute() when toggleMute != null:
return toggleMute(_that);case RemoteCommand_SetAudio() when setAudio != null:
return setAudio(_that);case RemoteCommand_SetSubtitle() when setSubtitle != null:
return setSubtitle(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  playPause,TResult Function()?  stop,TResult Function( BigInt positionSecs)?  seek,TResult Function()?  next,TResult Function()?  previous,TResult Function( int level)?  setVolume,TResult Function()?  toggleMute,TResult Function( int index)?  setAudio,TResult Function( int index)?  setSubtitle,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RemoteCommand_PlayPause() when playPause != null:
return playPause();case RemoteCommand_Stop() when stop != null:
return stop();case RemoteCommand_Seek() when seek != null:
return seek(_that.positionSecs);case RemoteCommand_Next() when next != null:
return next();case RemoteCommand_Previous() when previous != null:
return previous();case RemoteCommand_SetVolume() when setVolume != null:
return setVolume(_that.level);case RemoteCommand_ToggleMute() when toggleMute != null:
return toggleMute();case RemoteCommand_SetAudio() when setAudio != null:
return setAudio(_that.index);case RemoteCommand_SetSubtitle() when setSubtitle != null:
return setSubtitle(_that.index);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  playPause,required TResult Function()  stop,required TResult Function( BigInt positionSecs)  seek,required TResult Function()  next,required TResult Function()  previous,required TResult Function( int level)  setVolume,required TResult Function()  toggleMute,required TResult Function( int index)  setAudio,required TResult Function( int index)  setSubtitle,}) {final _that = this;
switch (_that) {
case RemoteCommand_PlayPause():
return playPause();case RemoteCommand_Stop():
return stop();case RemoteCommand_Seek():
return seek(_that.positionSecs);case RemoteCommand_Next():
return next();case RemoteCommand_Previous():
return previous();case RemoteCommand_SetVolume():
return setVolume(_that.level);case RemoteCommand_ToggleMute():
return toggleMute();case RemoteCommand_SetAudio():
return setAudio(_that.index);case RemoteCommand_SetSubtitle():
return setSubtitle(_that.index);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  playPause,TResult? Function()?  stop,TResult? Function( BigInt positionSecs)?  seek,TResult? Function()?  next,TResult? Function()?  previous,TResult? Function( int level)?  setVolume,TResult? Function()?  toggleMute,TResult? Function( int index)?  setAudio,TResult? Function( int index)?  setSubtitle,}) {final _that = this;
switch (_that) {
case RemoteCommand_PlayPause() when playPause != null:
return playPause();case RemoteCommand_Stop() when stop != null:
return stop();case RemoteCommand_Seek() when seek != null:
return seek(_that.positionSecs);case RemoteCommand_Next() when next != null:
return next();case RemoteCommand_Previous() when previous != null:
return previous();case RemoteCommand_SetVolume() when setVolume != null:
return setVolume(_that.level);case RemoteCommand_ToggleMute() when toggleMute != null:
return toggleMute();case RemoteCommand_SetAudio() when setAudio != null:
return setAudio(_that.index);case RemoteCommand_SetSubtitle() when setSubtitle != null:
return setSubtitle(_that.index);case _:
  return null;

}
}

}

/// @nodoc


class RemoteCommand_PlayPause extends RemoteCommand {
  const RemoteCommand_PlayPause(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_PlayPause);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'RemoteCommand.playPause()';
}


}




/// @nodoc


class RemoteCommand_Stop extends RemoteCommand {
  const RemoteCommand_Stop(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_Stop);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'RemoteCommand.stop()';
}


}




/// @nodoc


class RemoteCommand_Seek extends RemoteCommand {
  const RemoteCommand_Seek({required this.positionSecs}): super._();
  

 final  BigInt positionSecs;

/// Create a copy of RemoteCommand
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteCommand_SeekCopyWith<RemoteCommand_Seek> get copyWith => _$RemoteCommand_SeekCopyWithImpl<RemoteCommand_Seek>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_Seek&&(identical(other.positionSecs, positionSecs) || other.positionSecs == positionSecs));
}


@override
int get hashCode {
    return Object.hash(runtimeType,positionSecs);
}

@override
String toString() {
    return 'RemoteCommand.seek(positionSecs: $positionSecs)';
}


}

/// @nodoc
abstract mixin class $RemoteCommand_SeekCopyWith<$Res> implements $RemoteCommandCopyWith<$Res> {
  factory $RemoteCommand_SeekCopyWith(RemoteCommand_Seek value, $Res Function(RemoteCommand_Seek) _then) = _$RemoteCommand_SeekCopyWithImpl;
@useResult
$Res call({
 BigInt positionSecs
});




}
/// @nodoc
class _$RemoteCommand_SeekCopyWithImpl<$Res>
    implements $RemoteCommand_SeekCopyWith<$Res> {
  _$RemoteCommand_SeekCopyWithImpl(this._self, this._then);

  final RemoteCommand_Seek _self;
  final $Res Function(RemoteCommand_Seek) _then;

/// Create a copy of RemoteCommand
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? positionSecs = null,}) {
  return _then(RemoteCommand_Seek(
positionSecs: null == positionSecs ? _self.positionSecs : positionSecs // ignore: cast_nullable_to_non_nullable
as BigInt,
  ));
}


}

/// @nodoc


class RemoteCommand_Next extends RemoteCommand {
  const RemoteCommand_Next(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_Next);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'RemoteCommand.next()';
}


}




/// @nodoc


class RemoteCommand_Previous extends RemoteCommand {
  const RemoteCommand_Previous(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_Previous);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'RemoteCommand.previous()';
}


}




/// @nodoc


class RemoteCommand_SetVolume extends RemoteCommand {
  const RemoteCommand_SetVolume({required this.level}): super._();
  

 final  int level;

/// Create a copy of RemoteCommand
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteCommand_SetVolumeCopyWith<RemoteCommand_SetVolume> get copyWith => _$RemoteCommand_SetVolumeCopyWithImpl<RemoteCommand_SetVolume>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_SetVolume&&(identical(other.level, level) || other.level == level));
}


@override
int get hashCode {
    return Object.hash(runtimeType,level);
}

@override
String toString() {
    return 'RemoteCommand.setVolume(level: $level)';
}


}

/// @nodoc
abstract mixin class $RemoteCommand_SetVolumeCopyWith<$Res> implements $RemoteCommandCopyWith<$Res> {
  factory $RemoteCommand_SetVolumeCopyWith(RemoteCommand_SetVolume value, $Res Function(RemoteCommand_SetVolume) _then) = _$RemoteCommand_SetVolumeCopyWithImpl;
@useResult
$Res call({
 int level
});




}
/// @nodoc
class _$RemoteCommand_SetVolumeCopyWithImpl<$Res>
    implements $RemoteCommand_SetVolumeCopyWith<$Res> {
  _$RemoteCommand_SetVolumeCopyWithImpl(this._self, this._then);

  final RemoteCommand_SetVolume _self;
  final $Res Function(RemoteCommand_SetVolume) _then;

/// Create a copy of RemoteCommand
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? level = null,}) {
  return _then(RemoteCommand_SetVolume(
level: null == level ? _self.level : level // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class RemoteCommand_ToggleMute extends RemoteCommand {
  const RemoteCommand_ToggleMute(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_ToggleMute);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'RemoteCommand.toggleMute()';
}


}




/// @nodoc


class RemoteCommand_SetAudio extends RemoteCommand {
  const RemoteCommand_SetAudio({required this.index}): super._();
  

 final  int index;

/// Create a copy of RemoteCommand
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteCommand_SetAudioCopyWith<RemoteCommand_SetAudio> get copyWith => _$RemoteCommand_SetAudioCopyWithImpl<RemoteCommand_SetAudio>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_SetAudio&&(identical(other.index, index) || other.index == index));
}


@override
int get hashCode {
    return Object.hash(runtimeType,index);
}

@override
String toString() {
    return 'RemoteCommand.setAudio(index: $index)';
}


}

/// @nodoc
abstract mixin class $RemoteCommand_SetAudioCopyWith<$Res> implements $RemoteCommandCopyWith<$Res> {
  factory $RemoteCommand_SetAudioCopyWith(RemoteCommand_SetAudio value, $Res Function(RemoteCommand_SetAudio) _then) = _$RemoteCommand_SetAudioCopyWithImpl;
@useResult
$Res call({
 int index
});




}
/// @nodoc
class _$RemoteCommand_SetAudioCopyWithImpl<$Res>
    implements $RemoteCommand_SetAudioCopyWith<$Res> {
  _$RemoteCommand_SetAudioCopyWithImpl(this._self, this._then);

  final RemoteCommand_SetAudio _self;
  final $Res Function(RemoteCommand_SetAudio) _then;

/// Create a copy of RemoteCommand
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? index = null,}) {
  return _then(RemoteCommand_SetAudio(
index: null == index ? _self.index : index // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class RemoteCommand_SetSubtitle extends RemoteCommand {
  const RemoteCommand_SetSubtitle({required this.index}): super._();
  

 final  int index;

/// Create a copy of RemoteCommand
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteCommand_SetSubtitleCopyWith<RemoteCommand_SetSubtitle> get copyWith => _$RemoteCommand_SetSubtitleCopyWithImpl<RemoteCommand_SetSubtitle>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteCommand_SetSubtitle&&(identical(other.index, index) || other.index == index));
}


@override
int get hashCode {
    return Object.hash(runtimeType,index);
}

@override
String toString() {
    return 'RemoteCommand.setSubtitle(index: $index)';
}


}

/// @nodoc
abstract mixin class $RemoteCommand_SetSubtitleCopyWith<$Res> implements $RemoteCommandCopyWith<$Res> {
  factory $RemoteCommand_SetSubtitleCopyWith(RemoteCommand_SetSubtitle value, $Res Function(RemoteCommand_SetSubtitle) _then) = _$RemoteCommand_SetSubtitleCopyWithImpl;
@useResult
$Res call({
 int index
});




}
/// @nodoc
class _$RemoteCommand_SetSubtitleCopyWithImpl<$Res>
    implements $RemoteCommand_SetSubtitleCopyWith<$Res> {
  _$RemoteCommand_SetSubtitleCopyWithImpl(this._self, this._then);

  final RemoteCommand_SetSubtitle _self;
  final $Res Function(RemoteCommand_SetSubtitle) _then;

/// Create a copy of RemoteCommand
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? index = null,}) {
  return _then(RemoteCommand_SetSubtitle(
index: null == index ? _self.index : index // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
