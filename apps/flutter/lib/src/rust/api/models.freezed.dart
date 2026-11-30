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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RemoteCommand_PlayPause value)?  playPause,TResult Function( RemoteCommand_Stop value)?  stop,TResult Function( RemoteCommand_Seek value)?  seek,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RemoteCommand_PlayPause() when playPause != null:
return playPause(_that);case RemoteCommand_Stop() when stop != null:
return stop(_that);case RemoteCommand_Seek() when seek != null:
return seek(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RemoteCommand_PlayPause value)  playPause,required TResult Function( RemoteCommand_Stop value)  stop,required TResult Function( RemoteCommand_Seek value)  seek,}){
final _that = this;
switch (_that) {
case RemoteCommand_PlayPause():
return playPause(_that);case RemoteCommand_Stop():
return stop(_that);case RemoteCommand_Seek():
return seek(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RemoteCommand_PlayPause value)?  playPause,TResult? Function( RemoteCommand_Stop value)?  stop,TResult? Function( RemoteCommand_Seek value)?  seek,}){
final _that = this;
switch (_that) {
case RemoteCommand_PlayPause() when playPause != null:
return playPause(_that);case RemoteCommand_Stop() when stop != null:
return stop(_that);case RemoteCommand_Seek() when seek != null:
return seek(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  playPause,TResult Function()?  stop,TResult Function( BigInt positionSecs)?  seek,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RemoteCommand_PlayPause() when playPause != null:
return playPause();case RemoteCommand_Stop() when stop != null:
return stop();case RemoteCommand_Seek() when seek != null:
return seek(_that.positionSecs);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  playPause,required TResult Function()  stop,required TResult Function( BigInt positionSecs)  seek,}) {final _that = this;
switch (_that) {
case RemoteCommand_PlayPause():
return playPause();case RemoteCommand_Stop():
return stop();case RemoteCommand_Seek():
return seek(_that.positionSecs);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  playPause,TResult? Function()?  stop,TResult? Function( BigInt positionSecs)?  seek,}) {final _that = this;
switch (_that) {
case RemoteCommand_PlayPause() when playPause != null:
return playPause();case RemoteCommand_Stop() when stop != null:
return stop();case RemoteCommand_Seek() when seek != null:
return seek(_that.positionSecs);case _:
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

// dart format on
